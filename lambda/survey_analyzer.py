import json
import os
import boto3
import logging
import csv
import uuid
from io import StringIO, BytesIO
from datetime import datetime
import re

logger = logging.getLogger()
logger.setLevel(logging.INFO)

s3 = boto3.client('s3')

try:
    from openpyxl import load_workbook
    from openpyxl.styles import Alignment
except ImportError:
    raise ImportError("openpyxl library required")

# =============================================================================
# CONSTANTS
# =============================================================================

CLIMATE_TYPES = ['exposure', 'sensitivity', 'adaptation']
KEY_CLIMATE_INDICATORS = ['AGE', 'EROSION', 'PRODUCTIVITY', 'INCOME', 'PEST', 'SHADE', 'TRAINING', 'FERTILITY']

EXCEL_FIELD_MAPPING = {
    'indicator': 'indicator_type', 
    'variable': 'variable', 
    'abbreviation': 'abbreviation',
    'variable code': 'variable_code', 
    'indicator_code': 'indicator_code', 
    'sdf questions list': 'sdf_questions', 
    'result 0 (0%)': 'result_0', 
    'result 0.5 (50%)': 'result_50', 
    'result 1 (100%)': 'result_100',
    'notes': 'notes', 
    'weight exposure 1': 'weight_1', 
    'weight exposure 2': 'weight_2', 
    'weight exposure 3': 'weight_3'
}

# =============================================================================
# EVENT PARSING
# =============================================================================

def get_survey_name(event):
    """Extract survey name from event"""
    try:
        props = event.get("requestBody", {}).get("content", {}).get("application/json", {}).get("properties", [])
        return next((p.get("value") for p in props if p.get("name") == "survey_name"), 
                   "2024_survey_en_0010g00001lQzcfAAC-3551826")
    except:
        return "2024_survey_en_0010g00001lQzcfAAC-3551826"

def get_agent_suggestions(event):
    """Extract and parse agent suggestions from event"""
    try:
        props = event.get("requestBody", {}).get("content", {}).get("application/json", {}).get("properties", [])
        
        for prop in props:
            if prop.get("name") == "agent_suggestions":
                suggestions_raw = prop.get("value")
                logger.info(f"Raw agent suggestions type: {type(suggestions_raw)}")
                
                if isinstance(suggestions_raw, str):
                    logger.info(f"Raw string preview: {suggestions_raw[:200]}...")
                    try:
                        parsed = json.loads(suggestions_raw)
                        logger.info(f"JSON parsed successfully: {len(parsed)} suggestions")
                        return parsed
                    except json.JSONDecodeError:
                        logger.info("JSON parse failed, trying text parsing")
                        return parse_suggestions_from_string(suggestions_raw)
                elif isinstance(suggestions_raw, list):
                    logger.info(f"List received: {len(suggestions_raw)} suggestions")
                    return suggestions_raw
                    
        logger.warning("No agent_suggestions property found")
        return []
        
    except Exception as e:
        logger.error(f"Failed to parse agent suggestions: {e}")
        return []

def parse_suggestions_from_string(raw_string):
    """Parse suggestions from various string formats"""
    suggestions = []
    
    # Try JSON format first
    json_pattern = r'\{[^{}]*\}'
    json_matches = re.findall(json_pattern, raw_string)
    
    for match in json_matches:
        try:
            cleaned = match.replace("'", '"')
            suggestion = json.loads(cleaned)
            if 'indicator_code' in suggestion:
                suggestions.append(suggestion)
        except:
            continue
    
    # Fallback to key-value parsing
    if not suggestions:
        suggestions = parse_key_value_format(raw_string)
    
    logger.info(f"Text parsing result: {len(suggestions)} suggestions")
    return suggestions

def parse_key_value_format(text):
    """Parse key=value format suggestions"""
    suggestions = []
    parts = text.split('{')
    
    for part in parts[1:]:
        suggestion = {}
        pairs = part.split(',')
        
        for pair in pairs:
            if '=' in pair:
                key, value = pair.split('=', 1)
                key = key.strip()
                value = value.strip().strip('}').strip()
                
                if key == 'indicator_code':
                    suggestion['indicator_code'] = value
                elif key in ['template_question', 'match_question', 'code', 'dax', 'reasoning', 'confidence']:
                    suggestion[key] = value
                elif key == 'score':
                    try:
                        suggestion['score'] = float(value)
                    except:
                        suggestion['score'] = value
        
        if 'indicator_code' in suggestion:
            suggestions.append(suggestion)
    
    logger.info(f"Structured parsing extracted {len(suggestions)} suggestions")
    return suggestions

# =============================================================================
# FILE OPERATIONS
# =============================================================================

def classify_file_type(filename):
    """Classify file by type based on naming patterns"""
    name = filename.lower()
    
    file_types = {
        'SDF': ['sdf', 'fed'],
        'CURRENT_INDICATORS': ['current', 'dp', 'indicators'],
        'INDICATORS_MODEL': ['indicators', 'model'],
        'QUESTIONS_MODEL': ['questions', 'model'],
        'LEYENDA': ['leyenda'],
        'SYS': ['sys']
    }
    
    for file_type, keywords in file_types.items():
        if all(keyword in name for keyword in keywords):
            return file_type
    
    return 'INDICATORS' if name.endswith('indicators.csv') else 'OTHER'

def read_csv_from_s3(bucket, key):
    """Read and parse CSV file from S3"""
    try:
        obj = s3.get_object(Bucket=bucket, Key=key)
        content = obj['Body'].read().decode('utf-8')
        return list(csv.DictReader(StringIO(content)))
    except Exception as e:
        logger.error(f"Failed to read {key}: {e}")
        return []

def find_survey_files(bucket, survey_name):
    """Find all survey-related files using metadata and fallback search"""
    try:
        response = s3.list_objects_v2(Bucket=bucket, Prefix='documents/')
        contents = response.get('Contents', [])
    except Exception as e:
        logger.error(f"S3 list error: {e}")
        return []
    
    survey_files = []
    
    # Primary search: metadata files
    for obj in contents:
        if obj['Key'].endswith('.metadata.json'):
            try:
                metadata_obj = s3.get_object(Bucket=bucket, Key=obj['Key'])
                metadata = json.loads(metadata_obj['Body'].read().decode('utf-8'))
                source_excel = metadata.get('metadataAttributes', {}).get('source_excel_file', '')
                
                if survey_name in source_excel or survey_name in obj['Key']:
                    csv_key = obj['Key'].replace('.metadata.json', '')
                    try:
                        s3.head_object(Bucket=bucket, Key=csv_key)
                        survey_files.append({
                            'csv_key': csv_key, 
                            'filename': csv_key.split('/')[-1],
                            'metadata': metadata.get('metadataAttributes', {}),
                            'file_type': classify_file_type(csv_key.split('/')[-1])
                        })
                    except: 
                        continue
            except: 
                continue
    
    # Fallback search: direct filename matching
    if not survey_files:
        for obj in contents:
            if obj['Key'].endswith('.csv') and survey_name in obj['Key']:
                survey_files.append({
                    'csv_key': obj['Key'], 
                    'filename': obj['Key'].split('/')[-1], 
                    'metadata': {},
                    'file_type': classify_file_type(obj['Key'].split('/')[-1])
                })
    
    logger.info(f"Found {len(survey_files)} files")
    return survey_files

# =============================================================================
# DATA EXTRACTION
# =============================================================================

def get_field_value(row, field_names):
    """Get field value from row"""
    field_list = field_names if isinstance(field_names, list) else [field_names]
    for field in field_list:
        if field in row and row[field] and str(row[field]).strip():
            return str(row[field]).strip()
    return ''

def is_climate_indicator(text):
    """Check if text contains climate indicator keywords"""
    return any(climate_type in text.lower() for climate_type in CLIMATE_TYPES) if text else False

def extract_climate_questions(files, bucket):
    """Extract questions mapped to climate variables from SDF files"""
    sdf_files = [f for f in files if f['file_type'] == 'SDF']
    if not sdf_files: 
        return []
    
    rows = read_csv_from_s3(bucket, sdf_files[0]['csv_key'])
    questions = []
    
    # Find variable columns
    variable_columns = []
    if rows:
        headers = list(rows[0].keys())
        variable_columns = [h for h in headers if h and ('variable' in h.lower())]
    
    # Extract questions with climate variables
    for i, row in enumerate(rows):
        climate_vars = []
        
        # Check numbered variable columns (1-5)
        for col_num in range(1, 6):
            variable = row.get(f'Variable {col_num}', '').strip()
            if variable and is_climate_indicator(variable):
                climate_vars.append(variable)
        
        # Check other variable columns
        for col_name in variable_columns:
            variable = row.get(col_name, '').strip()
            if variable and is_climate_indicator(variable) and variable not in climate_vars:
                climate_vars.append(variable)
        
        if climate_vars:
            questions.append({
                'code': get_field_value(row, ['Code*', 'code']) or f"ROW_{i}",
                'text': get_field_value(row, ['Text of the question*', 'text']),
                'dax_name': get_field_value(row, ['DAX Name', 'dax_name']),
                'variables': climate_vars
            })
    
    logger.info(f"Extracted {len(questions)} climate questions")
    return questions

def extract_all_sdf_questions(files, bucket):
    """Extract all SDF questions for agent analysis"""
    sdf_files = [f for f in files if f['file_type'] == 'SDF']
    if not sdf_files: 
        return []
    
    rows = read_csv_from_s3(bucket, sdf_files[0]['csv_key'])
    all_questions = []
    
    for i, row in enumerate(rows):
        question_text = get_field_value(row, ['Text of the question*', 'text'])
        code = get_field_value(row, ['Code*', 'code']) or f"ROW_{i}"
        dax_name = get_field_value(row, ['DAX Name', 'dax_name'])
        
        if question_text and dax_name:
            all_questions.append({
                'code': code,
                'text': question_text,
                'dax_name': dax_name
            })
    
    logger.info(f"Extracted {len(all_questions)} total SDF questions")
    return all_questions

def extract_indicator_templates(files, bucket):
    """Extract indicator templates from model files"""
    model_files = [f for f in files if f['file_type'] == 'INDICATORS_MODEL']
    if not model_files: 
        return []
    
    rows = read_csv_from_s3(bucket, model_files[0]['csv_key'])
    templates = []
    
    for row in rows:
        indicator_code = get_field_value(row, ['indicator_code', 'Variable code'])
        if not indicator_code or indicator_code == '----': 
            continue
        
        # Determine indicator type
        indicator_raw = get_field_value(row, ['INDICATOR', 'Indicator']).upper()
        type_mapping = {
            'SENSITIVITY': 'sensitivity', 
            'ADAPTATION': 'adaptation', 
            'EXPOSURE': 'exposure', 
            'GENERIC': 'generic'
        }
        indicator_type = type_mapping.get(indicator_raw)
        
        if not indicator_type:
            if indicator_code.lower().startswith('gen_'):
                indicator_type = 'generic'
            else:
                indicator_type = next((t for t in CLIMATE_TYPES if t in indicator_code.lower()), 'unknown')
        
        # Parse expected questions
        expected_questions_raw = get_field_value(row, ['Questions to use', 'questions_to_use', 'SDF Questions List'])
        expected_questions = []
        if expected_questions_raw:
            expected_questions = [q.strip() for q in expected_questions_raw.replace('\n', ',').split(',') if q.strip()]
        
        templates.append({
            'indicator_code': indicator_code,
            'indicator_type': indicator_type,
            'variable': get_field_value(row, ['Variable']),
            'abbreviation': get_field_value(row, ['Abbreviation']),
            'context': get_field_value(row, ['Context', 'Domain (context)']),
            'expected_questions': expected_questions,
            'result_0': get_field_value(row, ['Not sensitive: 0 (0%)', 'result 0 (0%)', 'Level 1']),
            'result_50': get_field_value(row, ['Sensitive: 0.5 (50%)', 'result 0.5 (50%)', 'Level 2']),
            'result_100': get_field_value(row, ['Very sensitive: 1 (100%)', 'result 1 (100%)', 'Level 3']),
            'weight_1': get_field_value(row, ['weight EXP 1', 'weight exposure 1', 'Weight EXP 1']),
            'weight_2': get_field_value(row, ['weight EXP 2', 'weight exposure 2', 'Weight EXP 2']),
            'weight_3': get_field_value(row, ['weight EXP 3', 'weight exposure 3', 'Weight EXP 3']),
            'formula': get_field_value(row, ['Formula', 'formula'])
        })
    
    logger.info(f"Extracted {len(templates)} templates")
    return templates

def extract_existing_indicators(bucket, survey_name):
    """Extract existing indicators from Excel file"""
    excel_key = find_excel_file(bucket, survey_name)
    if not excel_key:
        raise ValueError(f"Excel file not found: {survey_name}")
    
    excel_obj = s3.get_object(Bucket=bucket, Key=excel_key)
    workbook = load_workbook(BytesIO(excel_obj['Body'].read()))
    
    sheet = next((workbook[name] for name in workbook.sheetnames 
                 if name.strip().upper() == 'INDICATORS'), None)
    if not sheet:
        raise ValueError("INDICATORS sheet not found")
    
    existing_structure = []
    headers = [cell.value for cell in sheet[1]]
    
    for row_idx in range(2, sheet.max_row + 1):
        row_data = {}
        for col_idx, header in enumerate(headers, 1):
            if header:
                cell_value = sheet.cell(row=row_idx, column=col_idx).value
                row_data[header.strip().lower()] = cell_value if cell_value is not None else ''
        
        if row_data.get('indicator_code'):
            existing_structure.append(row_data)
    
    logger.info(f"Found {len(existing_structure)} existing indicators")
    return existing_structure

def find_excel_file(bucket, survey_name):
    excel_key = f"documents/general-data-source/acra/{survey_name}.xlsx"
    try:
        s3.head_object(Bucket=bucket, Key=excel_key)
        return excel_key
    except:
        base_name = "_".join(survey_name.split('_')[:3])
        response = s3.list_objects_v2(Bucket=bucket, Prefix="documents/general-data-source/acra/")
        
        for obj in response.get('Contents', []):
            if obj['Key'].endswith('.xlsx') and base_name in obj['Key']:
                return obj['Key']
        return None

# =============================================================================
# AGENT DATA PREPARATION
# =============================================================================

def calculate_priority_score(status, template_questions, mapped_questions, indicator_code):
    """Calculate priority score for agent processing"""
    if status == 'MISSING' and template_questions:
        priority_score = 10
        reason = "No current mappings but has template questions"
    elif status == 'MATCH' and template_questions and len(mapped_questions) < len(template_questions):
        priority_score = 8
        reason = "Has some mappings but template expects more"
    elif template_questions and not mapped_questions:
        priority_score = 7
        reason = "Has template expectations but no current mappings"
    elif status == 'MATCH' and template_questions and len(template_questions) > 2:
        priority_score = 5
        reason = "Has mappings but could benefit from additional suggestions"
    else:
        priority_score = 1
        reason = "Low priority"
    
    # Boost for key climate indicators
    if any(key in indicator_code.upper() for key in KEY_CLIMATE_INDICATORS):
        priority_score += 2
        reason += " (Key climate indicator)"
    
    return priority_score, reason

def prepare_agent_data(climate_questions, templates, existing_structure, all_sdf_questions):
    """Prepare structured data for agent analysis"""
    question_mappings = create_question_mappings(climate_questions)
    template_lookup = {t['indicator_code']: t for t in templates}
    
    indicators_for_agent = []
    mapped_questions_list = []
    
    for question in climate_questions:
        mapped_questions_list.append(question['dax_name'])
    
    for existing in existing_structure:
        indicator_code = existing.get('indicator_code', '')
        template = template_lookup.get(indicator_code, {})
        
        mapped_questions = question_mappings.get(indicator_code, [])
        if not mapped_questions:
            mapped_questions = find_partial_matches(indicator_code, question_mappings)
        
        indicator_type = existing.get('indicator', '').lower()
        status = determine_indicator_status(mapped_questions, indicator_type)
        
        template_questions = template.get('expected_questions', [])
        priority_score, reason = calculate_priority_score(status, template_questions, mapped_questions, indicator_code)
        
        current_sdf_list = existing.get('sdf questions list', '').split(', ') if existing.get('sdf questions list') else []
        current_sdf_list = [item.strip() for item in current_sdf_list if item.strip()]
        current_dax_names = [q['dax_name'] for q in mapped_questions] + current_sdf_list
            
        indicators_for_agent.append({
            'indicator_code': indicator_code,
            'indicator_type': indicator_type,
            'template_questions': template_questions,
            'current_mappings': current_sdf_list,
            'current_dax_names': current_dax_names,
            'variable': existing.get('variable', '') or template.get('variable', ''),
            'context': existing.get('domain (context)', '') or template.get('context', ''),
            'status': status,
            'priority_score': priority_score,
            'inclusion_reason': reason
        })
    
    indicators_for_agent.sort(key=lambda x: x['priority_score'], reverse=True)
    
    logger.info(f"Prepared {len(indicators_for_agent)} indicators for agent")
    
    return {
        'indicators_needing_suggestions': indicators_for_agent,
        'sdf_questions_for_analysis': all_sdf_questions,
        'mapped_questions_to_exclude': mapped_questions_list,
        'approach': 'agent_sdf_analysis'
    }

def create_question_mappings(climate_questions):
    """Create mappings from climate questions"""
    question_mappings = {}
    for question in climate_questions:
        for variable in question['variables']:
            if variable not in question_mappings:
                question_mappings[variable] = []
            question_mappings[variable].append({
                'dax_name': question['dax_name'],
                'text': question['text'],
                'code': question['code']
            })
    return question_mappings

def find_partial_matches(indicator_code, question_mappings):
    """Find partial matches for indicator code"""
    for mapped_var, questions_list in question_mappings.items():
        if (indicator_code.lower() in mapped_var.lower() or 
            mapped_var.lower() in indicator_code.lower() or
            any(word in mapped_var.lower() for word in indicator_code.lower().split() if len(word) > 3)):
            return questions_list
    return []

def determine_indicator_status(mapped_questions, indicator_type):
    """Determine indicator processing status"""
    if mapped_questions:
        return 'MATCH'
    elif indicator_type == 'generic':
        return 'CALCULATED'
    elif indicator_type == 'exposure':
        return 'EXTERNAL'
    else:
        return 'MISSING'

# =============================================================================
# AGENT SUGGESTIONS INTEGRATION
# =============================================================================

def integrate_agent_suggestions(climate_questions, templates, existing_structure, agent_suggestions):
    """Integrate agent suggestions into indicator structure"""
    logger.info(f"Integrating {len(agent_suggestions)} agent suggestions")
    
    # Log first few suggestions
    for i, suggestion in enumerate(agent_suggestions[:3]):
        logger.info(f"Suggestion {i+1}: {suggestion}")
    
    question_mappings = create_question_mappings(climate_questions)
    template_lookup = {t['indicator_code']: t for t in templates}
    agent_suggestions_lookup = create_agent_suggestions_lookup(agent_suggestions)
    
    enhanced_indicators = []
    
    for existing in existing_structure:
        indicator_code = existing.get('indicator_code', '')
        template = template_lookup.get(indicator_code, {})
        
        enhanced = build_indicator_structure(existing, template, indicator_code, question_mappings)
        
        suggestions_for_indicator = agent_suggestions_lookup.get(indicator_code, [])
        logger.info(f"Building notes for {indicator_code}: {len(suggestions_for_indicator)} suggestions")
        enhanced['notes'] = build_indicator_notes(enhanced, template, suggestions_for_indicator)
        
        enhanced_indicators.append(enhanced)
    
    logger.info(f"Integration complete")
    return enhanced_indicators

def create_agent_suggestions_lookup(agent_suggestions):
    """Create lookup dictionary for agent suggestions by indicator code"""
    agent_suggestions_lookup = {}
    
    logger.info(f"Creating lookup for {len(agent_suggestions)} suggestions")
    
    for i, suggestion in enumerate(agent_suggestions):
        indicator_code = suggestion.get('indicator_code', '')
        logger.info(f"Suggestion {i+1} indicator_code: '{indicator_code}'")
        
        if indicator_code not in agent_suggestions_lookup:
            agent_suggestions_lookup[indicator_code] = []
        agent_suggestions_lookup[indicator_code].append(suggestion)
    
    logger.info(f"Lookup created with keys: {list(agent_suggestions_lookup.keys())}")
    return agent_suggestions_lookup

def build_indicator_structure(existing, template, indicator_code, question_mappings):
    """Build enhanced indicator structure"""
    mapped_questions = question_mappings.get(indicator_code, [])
    if not mapped_questions:
        mapped_questions = find_partial_matches(indicator_code, question_mappings)
    
    indicator_type = existing.get('indicator', '').lower()
    
    enhanced = {
        'indicator_type': indicator_type,
        'indicator_code': indicator_code,
        'variable': existing.get('variable', '') or template.get('variable', ''),
        'abbreviation': existing.get('abbreviation', '') or template.get('abbreviation', ''),
        'context': existing.get('domain (context)', '') or template.get('context', ''),
        'existing_formula': existing.get('formula\nno edit', '') or existing.get('formula\r\nno edit', ''),
        'weight_1': existing.get('weight exposure 1', '') or template.get('weight_1', ''),
        'weight_2': existing.get('weight exposure 2', '') or template.get('weight_2', ''),
        'weight_3': existing.get('weight exposure 3', '') or template.get('weight_3', ''),
        'status': determine_indicator_status(mapped_questions, indicator_type)
    }
    
    # Set result values
    result_fields = [
        ('result_0', ['result 0 (0%)', 'level 1', 'not sensitive: 0 (0%)']),
        ('result_50', ['result 0.5 (50%)', 'level 2', 'sensitive: 0.5 (50%)']),
        ('result_100', ['result 1 (100%)', 'level 3', 'very sensitive: 1 (100%)'])
    ]
    
    for result_field, existing_keys in result_fields:
        existing_value = next((existing[key] for key in existing_keys if existing.get(key)), '')
        template_value = template.get(result_field, '')
        enhanced[result_field] = existing_value or template_value
    
    # Set SDF questions
    if mapped_questions:
        sdf_dax_names = [q['dax_name'] for q in mapped_questions]
        enhanced['sdf_questions_list'] = ', '.join(sdf_dax_names)
    else:
        enhanced['sdf_questions_list'] = existing.get('sdf questions list', '')
    
    return enhanced

def build_indicator_notes(enhanced, template, agent_suggestions_for_indicator):
    """Build comprehensive notes for indicator"""
    notes_parts = []
    
    # Template expectations
    template_questions = template.get('expected_questions', [])
    if template_questions and enhanced['status'] not in ['CALCULATED', 'EXTERNAL']:
        notes_parts.append("TEMPLATE EXPECTS:")
        notes_parts.extend([f"• {q}" for q in template_questions])
    
    # Debug logging
    logger.info(f"Building notes for {enhanced['indicator_code']}: status={enhanced['status']}, suggestions={len(agent_suggestions_for_indicator)}")
    
    # Agent suggestions
    if agent_suggestions_for_indicator:
        notes_parts.append("\nACRA AGENT SUGGESTIONS:")
        
        for i, suggestion in enumerate(agent_suggestions_for_indicator[:3], 1):
            notes_parts.extend(format_suggestion_entry(i, suggestion))

    elif enhanced['status'] not in ['CALCULATED', 'EXTERNAL', 'MATCH']:
        notes_parts.append("\nNO MATCHES: No suitable questions found")
    
    final_notes = '\n'.join(notes_parts)
    logger.info(f"Final notes for {enhanced['indicator_code']}: {len(final_notes)} chars")
    return final_notes

def format_suggestion_entry(index, suggestion):
    """Format individual suggestion entry"""
    parts = [f"\n{index}."]
    
    template_q = suggestion.get('template_question', '')
    if template_q:
        parts.append(f"   Template: {template_q[:50]}{'...' if len(template_q) > 50 else ''}")
    
    code = suggestion.get('code', '')
    dax = suggestion.get('dax', '')
    if code and dax:
        parts.append(f"   Code: {code} | DAX: {dax}")
    
    score = suggestion.get('score', 0)
    if score:
        parts.append(f"   Score: {score:.0%}")
    
    reasoning = suggestion.get('reasoning', '')
    if reasoning:
        parts.append(f"   Reasoning: {reasoning[:100]}{'...' if len(reasoning) > 100 else ''}")
    
    return parts

# =============================================================================
# EXCEL GENERATION
# =============================================================================

def create_enhanced_excel(survey_name, indicators, bucket):
    """Create enhanced Excel file with agent suggestions"""
    session_id = f"{datetime.now().strftime('%Y%m%d_%H%M%S')}_{str(uuid.uuid4())[:8]}"
    
    excel_key = find_excel_file(bucket, survey_name)
    excel_obj = s3.get_object(Bucket=bucket, Key=excel_key)
    workbook = load_workbook(BytesIO(excel_obj['Body'].read()))
    
    sheet = next((workbook[name] for name in workbook.sheetnames 
                 if name.strip().upper() == 'INDICATORS'), None)
    if not sheet:
        raise ValueError("INDICATORS sheet not found")
    
    update_worksheet_with_indicators(sheet, indicators)
    
    output_key = f"sessions/{session_id}/output/{survey_name}_enhanced_agent_sdf.xlsx"
    save_workbook_to_s3(workbook, bucket, output_key)
    save_session_metadata(bucket, session_id, survey_name, output_key, excel_key, len(indicators))
    
    return {
        "session_id": session_id, 
        "enhanced_xlsx_key": output_key,
        "file_info": f"Enhanced: {survey_name}_enhanced_agent_sdf.xlsx",
        "processing_status": "completed", 
        "indicators_count": len(indicators),
        "original_xlsx_key": excel_key,
        "approach": "agent_sdf_analysis"
    }

def update_worksheet_with_indicators(sheet, indicators):
    """Update worksheet with enhanced indicator data"""
    columns = map_excel_columns(sheet)
    
    for idx, indicator in enumerate(indicators, start=2):
        if idx > sheet.max_row:
            break
        update_indicator_row(sheet, idx, indicator, columns)

def map_excel_columns(sheet):
    """Map Excel column headers to field names"""
    columns = {}
    for col_idx, cell in enumerate(sheet[1], 1):
        if cell.value:
            header = str(cell.value).strip().lower()
            for excel_header, field_name in EXCEL_FIELD_MAPPING.items():
                if excel_header.lower() == header:
                    columns[field_name] = col_idx
                    break
    return columns

def update_indicator_row(sheet, row_idx, indicator, columns):
    """Update single indicator row in Excel"""
    updates = {
        'sdf_questions': indicator.get('sdf_questions_list', '').replace(', ', '\n'),
        'result_0': indicator.get('result_0', ''),
        'result_50': indicator.get('result_50', ''),
        'result_100': indicator.get('result_100', ''),
        'notes': indicator.get('notes', ''),
        'weight_1': indicator.get('weight_1', ''),
        'weight_2': indicator.get('weight_2', ''),
        'weight_3': indicator.get('weight_3', '')
    }
    
    for field, value in updates.items():
        if field in columns and value:
            cell = sheet.cell(row=row_idx, column=columns[field])
            
            if field.startswith('weight_') and value:
                try:
                    cell.value = float(value) if '.' in str(value) else int(float(value))
                except:
                    cell.value = value
            else:
                cell.value = value
            
            cell.alignment = Alignment(vertical='top', wrap_text=True, horizontal='left')
    
    # Set row height based on notes content
    notes_content = indicator.get('notes', '')
    notes_lines = notes_content.count('\n') + 1 if notes_content else 1
    sheet.row_dimensions[row_idx].height = max(notes_lines * 22, 100)
    
    # Set column widths
    column_widths = {
        'A': 15, 'B': 20, 'C': 15, 'D': 20, 'E': 25, 'F': 45, 
        'G': 35, 'H': 35, 'I': 35, 'J': 100, 'K': 20, 'L': 12, 'M': 12, 'N': 12
    }
    for col_letter, width in column_widths.items():
        sheet.column_dimensions[col_letter].width = width

def save_workbook_to_s3(workbook, bucket, output_key):
    """Save workbook to S3"""
    output_stream = BytesIO()
    workbook.save(output_stream)
    output_stream.seek(0)
    
    s3.put_object(
        Bucket=bucket, 
        Key=output_key, 
        Body=output_stream.getvalue(),
        ContentType='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
    )

def save_session_metadata(bucket, session_id, survey_name, output_key, excel_key, indicators_count):
    """Save session metadata"""
    metadata = {
        "session_id": session_id, 
        "survey_name": survey_name,
        "created_at": datetime.now().isoformat(),
        "files": {"enhanced_xlsx": output_key, "original_xlsx": excel_key},
        "summary": {"total_indicators": indicators_count, "approach": "agent_sdf_analysis"},
        "semantic_analysis": {"agent_driven": True, "sdf_csv_direct": True}
    }
    
    s3.put_object(
        Bucket=bucket, 
        Key=f"sessions/{session_id}/metadata.json",
        Body=json.dumps(metadata, indent=2).encode('utf-8'), 
        ContentType='application/json'
    )

# =============================================================================
# REQUEST HANDLERS
# =============================================================================

def handle_analyze_request(survey_name, climate_questions, templates, existing_structure, all_sdf_questions):
    """Handle analyze request - prepare data for agent"""
    agent_data = prepare_agent_data(climate_questions, templates, existing_structure, all_sdf_questions)
    
    return {
        "survey_name": survey_name,
        "approach": "agent_sdf_analysis",
        "data_for_agent": {
            "indicators_needing_suggestions": agent_data['indicators_needing_suggestions'],
            "sdf_questions_for_analysis": agent_data['sdf_questions_for_analysis'],
            "mapped_questions_to_exclude": agent_data['mapped_questions_to_exclude'],
            "approach_description": "Agent analyzes SDF CSV data directly for semantic matching"
        },
        "summary": {
            "total_indicators": len(existing_structure),
            "priority_indicators_selected": len(agent_data['indicators_needing_suggestions']),
            "sdf_questions_available": len(all_sdf_questions),
            "description": "Agent-driven semantic analysis of SDF CSV data"
        },
        "processing_status": "ready_for_agent_sdf_analysis"
    }

def handle_generate_request(event, survey_name, climate_questions, templates, existing_structure, bucket):
    """Handle generate request - process agent suggestions and create Excel"""
    agent_suggestions = get_agent_suggestions(event)
    
    if not agent_suggestions:
        logger.warning("No agent suggestions provided")
        agent_suggestions = []
    else:
        logger.info(f"Using {len(agent_suggestions)} agent suggestions")
    
    enhanced_indicators = integrate_agent_suggestions(climate_questions, templates, existing_structure, agent_suggestions)
    excel_info = create_enhanced_excel(survey_name, enhanced_indicators, bucket)
    
    indicators_with_current_mappings = sum(1 for i in enhanced_indicators if i.get('status') == 'MATCH')
    indicators_with_suggestions = len(set(s.get('indicator_code') for s in agent_suggestions if s.get('indicator_code')))
    
    logger.info(f"Processing completed: {excel_info['session_id']}")
    
    return {
        "survey_name": survey_name,
        "approach": "agent_sdf_analysis",
        "summary": {
            "total_indicators": len(enhanced_indicators),
            "indicators_with_current_mappings": indicators_with_current_mappings,
            "indicators_with_suggestions": indicators_with_suggestions,
            "total_suggestions": len(agent_suggestions),
            "description": "Enhanced Excel with agent SDF analysis suggestions"
        },
        "session_info": excel_info,
        "processing_status": "completed",
        "semantic_analysis": {
            "approach": "agent_sdf_direct_analysis",
            "sdf_questions_analyzed": len(existing_structure),
            "suggestions_generated": len(agent_suggestions),
            "agent_driven": True
        }
    }

def build_lambda_response(event, result):
    """Build standardized Lambda response"""
    return {
        "messageVersion": event.get("messageVersion"),
        "response": {
            "actionGroup": event.get("actionGroup"), 
            "apiPath": event.get("apiPath"),
            "httpMethod": event.get("httpMethod"), 
            "httpStatusCode": 200,
            "responseBody": {
                "application/json": {
                    "body": json.dumps(result)
                }
            }
        },
        "sessionAttributes": event.get("sessionAttributes", {}),
        "promptSessionAttributes": event.get("promptSessionAttributes", {})
    }

# =============================================================================
# MAIN HANDLER
# =============================================================================

def handler(event, context):
    """Main Lambda handler for agent survey processing"""
    logger.info("=== Agent SDF Analysis Survey Processor ===")
    
    survey_name = get_survey_name(event)
    bucket = os.environ.get('S3_BUCKET')
    api_path = event.get("apiPath", "/analyze")
    
    logger.info(f"Survey: {survey_name}, API Path: {api_path}")
    
    try:
        files = find_survey_files(bucket, survey_name)
        if not files: 
            raise ValueError(f"No files found for survey: {survey_name}")
        
        logger.info(f"Found {len(files)} files")
        
        climate_questions = extract_climate_questions(files, bucket)
        all_sdf_questions = extract_all_sdf_questions(files, bucket)
        templates = extract_indicator_templates(files, bucket)
        existing_structure = extract_existing_indicators(bucket, survey_name)
        
        logger.info(f"Extracted: {len(climate_questions)} climate questions, {len(all_sdf_questions)} SDF questions, {len(templates)} templates, {len(existing_structure)} indicators")
        
        if api_path == "/analyze":
            result = handle_analyze_request(survey_name, climate_questions, templates, existing_structure, all_sdf_questions)
        elif api_path == "/generate":
            result = handle_generate_request(event, survey_name, climate_questions, templates, existing_structure, bucket)
        else:
            raise ValueError(f"Unknown API path: {api_path}")
        
        logger.info(f"=== Agent SDF analysis completed: {api_path} ===")
        
    except Exception as e:
        logger.error(f"Agent SDF analysis failed: {str(e)}")
        result = {
            "survey_name": survey_name, 
            "error": str(e), 
            "processing_status": "failed",
            "approach": "agent_sdf_analysis"
        }
    
    return build_lambda_response(event, result)
