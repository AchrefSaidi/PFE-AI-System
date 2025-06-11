import json
import os
import boto3
import logging
import csv
import uuid
from io import StringIO, BytesIO
from datetime import datetime

logger = logging.getLogger()
logger.setLevel(logging.INFO)
s3 = boto3.client('s3')

try:
    from openpyxl import load_workbook
except ImportError:
    raise ImportError("openpyxl library required. Attach the openpyxl Lambda layer.")

CLIMATE_TYPES = ['exposure', 'sensitivity', 'adaptation']
FILE_PATTERNS = [
    (['sdf', 'fed'], 'SDF'),
    (['current', 'dp', 'indicators'], 'CURRENT_INDICATORS'), 
    (['indicators', 'model'], 'INDICATORS_MODEL'),
    (lambda name: name.endswith('indicators.csv'), 'INDICATORS')
]

EXCEL_MAPPING = {
    'indicator': 'indicator_type', 'variable': 'variable', 'abbreviation': 'abbreviation',
    'variable code': 'variable_code', 'indicator_code': 'indicator_code', 
    'sdf questions list': 'sdf_questions', 'result 0 (0%)': 'result_0', 
    'result 0.5 (50%)': 'result_50', 'result 1 (100%)': 'result_100',
    'notes': 'notes', 'weight exposure 1': 'weight_1', 'weight exposure 2': 'weight_2', 
    'weight exposure 3': 'weight_3'
}

def get_survey_name(event):
    """Extract survey name from event"""
    try:
        props = event.get("requestBody", {}).get("content", {}).get("application/json", {}).get("properties", [])
        return next((p.get("value") for p in props if p.get("name") == "survey_name"), 
                   "2024_survey_en_0010g00001lQzcfAAC-3551826")
    except:
        return "2024_survey_en_0010g00001lQzcfAAC-3551826"

def classify_file(filename):
    """Determine file type"""
    name = filename.lower()
    for patterns, file_type in FILE_PATTERNS:
        if callable(patterns):
            if patterns(name): return file_type
        elif all(keyword in name for keyword in patterns):
            return file_type
    return 'OTHER'

def read_csv(bucket, key):
    """Read CSV from S3"""
    try:
        obj = s3.get_object(Bucket=bucket, Key=key)
        content = obj['Body'].read().decode('utf-8')
        return list(csv.DictReader(StringIO(content)))
    except Exception as e:
        logger.error(f"Failed to read {key}: {e}")
        return []

def find_survey_files(bucket, survey_name):
    """Find survey files"""
    logger.info(f"Looking for: {survey_name}")
    
    try:
        response = s3.list_objects_v2(Bucket=bucket, Prefix='documents/')
        contents = response.get('Contents', [])
    except Exception as e:
        logger.error(f"S3 list error: {e}")
        return []
    
    survey_files = []
    
    # metadata discovery
    for obj in contents:
        if not obj['Key'].endswith('.metadata.json'): continue
        try:
            metadata_obj = s3.get_object(Bucket=bucket, Key=obj['Key'])
            metadata = json.loads(metadata_obj['Body'].read().decode('utf-8'))
            source_excel = metadata.get('metadataAttributes', {}).get('source_excel_file', '')
            
            if survey_name in source_excel or survey_name in obj['Key']:
                csv_key = obj['Key'].replace('.metadata.json', '')
                try:
                    s3.head_object(Bucket=bucket, Key=csv_key)
                    survey_files.append({
                        'csv_key': csv_key, 'filename': csv_key.split('/')[-1],
                        'metadata': metadata.get('metadataAttributes', {})
                    })
                except: continue
        except: continue
    
    # Fallback to filename matching
    if not survey_files:
        survey_files = [{'csv_key': obj['Key'], 'filename': obj['Key'].split('/')[-1], 'metadata': {}} 
                       for obj in contents if obj['Key'].endswith('.csv') and survey_name in obj['Key']]
    
    logger.info(f"Found {len(survey_files)} files")
    return survey_files

def get_value(row, keys):
    """Get value from row using multiple possible keys"""
    for key in keys if isinstance(keys, list) else [keys]:
        if key in row and row[key] and str(row[key]).strip():
            return str(row[key]).strip()
    return ''

def is_climate_related(text):
    """Check if text contains climate keywords"""
    return any(climate_type in text.lower() for climate_type in CLIMATE_TYPES) if text else False

def extract_questions(files, bucket):
    """Extract climate questions from SDF files"""
    sdf_files = [f for f in files if classify_file(f['filename']) == 'SDF']
    if not sdf_files: return []
    
    rows = read_csv(bucket, sdf_files[0]['csv_key'])
    questions = []
    
    variable_columns = []
    if rows:
        headers = list(rows[0].keys())
        for header in headers:
            if header and ('variable' in header.lower() or 'Variable' in header):
                variable_columns.append(header)
    
    logger.info(f"Found variable columns: {variable_columns}")
    
    for i, row in enumerate(rows):
        climate_vars = []
        
        # Check both numbered and named variable columns
        for col_num in range(1, 6):
            variable = row.get(f'Variable {col_num}', '').strip()
            if variable and is_climate_related(variable):
                climate_vars.append(variable)
        
        for col_name in variable_columns:
            variable = row.get(col_name, '').strip()
            if variable and is_climate_related(variable) and variable not in climate_vars:
                climate_vars.append(variable)
        
        if climate_vars:
            questions.append({
                'code': get_value(row, ['Code*', 'code']) or f"ROW_{i}",
                'text': get_value(row, ['Text of the question*', 'text']),
                'dax_name': get_value(row, ['DAX Name', 'dax_name']),
                'variables': climate_vars
            })
    
    logger.info(f"Extracted {len(questions)} questions with climate variables")
    return questions

def extract_templates(files, bucket):
    """Extract indicator templates"""
    model_files = [f for f in files if classify_file(f['filename']) == 'INDICATORS_MODEL']
    if not model_files: return []
    
    rows = read_csv(bucket, model_files[0]['csv_key'])
    templates = []
    
    for row in rows:
        indicator_code = get_value(row, ['indicator_code', 'Variable code'])
        if not indicator_code: continue
        
        indicator_raw = get_value(row, ['INDICATOR', 'Indicator']).upper()
        type_map = {'SENSITIVITY': 'sensitivity', 'ADAPTATION': 'adaptation', 'EXPOSURE': 'exposure'}
        indicator_type = type_map.get(indicator_raw)
        
        if not indicator_type:
            code_lower = indicator_code.lower()
            for climate_type in CLIMATE_TYPES:
                if climate_type in code_lower:
                    indicator_type = climate_type
                    break
            else:
                indicator_type = 'unknown'
        
        templates.append({
            'indicator_code': indicator_code,
            'indicator_type': indicator_type,
            'context': get_value(row, ['Context']),
            'result_0': get_value(row, ['Not sensitive: 0 (0%)', 'result 0 (0%)']),
            'result_50': get_value(row, ['Sensitive: 0.5 (50%)', 'result 0.5 (50%)']),
            'result_100': get_value(row, ['Very sensitive: 1 (100%)', 'result 1 (100%)']),
            'weight_1': get_value(row, ['weight EXP 1', 'weight exposure 1', 'Weight EXP 1']),
            'weight_2': get_value(row, ['weight EXP 2', 'weight exposure 2', 'Weight EXP 2']),
            'weight_3': get_value(row, ['weight EXP 3', 'weight exposure 3', 'Weight EXP 3'])
        })
    
    return templates

def extract_indicators(files, bucket):
    """Extract current indicators"""
    indicator_files = [f for f in files if classify_file(f['filename']) in ['INDICATORS', 'CURRENT_INDICATORS']]
    indicators = []
    
    for file_info in indicator_files:
        rows = read_csv(bucket, file_info['csv_key'])
        for row in rows:
            indicator_text = get_value(row, ['INDICATOR', 'Indicator'])
            code = get_value(row, ['indicator_code', 'Variable code', 'Variable'])
            
            if is_climate_related(indicator_text) or is_climate_related(code):
                indicators.append({
                    'type': indicator_text.lower() if indicator_text else 'unknown',
                    'code': code,
                    'variable': get_value(row, ['Variable']),
                    'abbreviation': get_value(row, ['Abbreviation']),
                    'file': file_info['filename']
                })
    
    return indicators

def build_indicators(questions, templates, existing_indicators):
    """Build indicators"""
    abbrev_lookup = {ind['code']: ind['abbreviation'] for ind in existing_indicators if ind.get('abbreviation')}
    indicators_by_code = {}
    
    for question in questions:
        for variable in question['variables']:
            # Find matching template
            template = next((t for t in templates 
                           if t['indicator_code'].lower() == variable.lower() or 
                           variable.lower() in t['indicator_code'].lower()), None)
            
            if variable not in indicators_by_code:
                if template:
                    indicators_by_code[variable] = {
                        'indicator_code': template['indicator_code'],
                        'indicator_type': template['indicator_type'],
                        'abbreviation': abbrev_lookup.get(template['indicator_code'], ''),
                        'context': template['context'],
                        'result_0': template['result_0'],
                        'result_50': template['result_50'],
                        'result_100': template['result_100'],
                        'weight_1': template['weight_1'],
                        'weight_2': template['weight_2'],
                        'weight_3': template['weight_3'],
                        'status': 'READY_FOR_INDICATORS_PAGE'
                    }
                else:
                    indicators_by_code[variable] = {
                        'indicator_code': variable,
                        'indicator_type': 'unknown',
                        'abbreviation': '',
                        'context': 'TBD',
                        'result_0': 'NEEDS_TEMPLATE_DEFINITION',
                        'result_50': 'NEEDS_TEMPLATE_DEFINITION', 
                        'result_100': 'NEEDS_TEMPLATE_DEFINITION',
                        'weight_1': '', 'weight_2': '', 'weight_3': '',
                        'status': 'NEEDS_TEMPLATE'
                    }
                indicators_by_code[variable]['questions'] = []
                indicators_by_code[variable]['codes'] = []
                indicators_by_code[variable]['texts'] = []
            
            # Add question info
            if question['dax_name'] not in indicators_by_code[variable]['questions']:
                indicators_by_code[variable]['questions'].append(question['dax_name'])
                indicators_by_code[variable]['codes'].append(question['code'])
                indicators_by_code[variable]['texts'].append(question['text'])
    
    indicators = []
    for indicator in indicators_by_code.values():
        indicator['sdf_questions_list'] = ', '.join(indicator['questions'])
        indicator['question_code'] = ', '.join(indicator['codes'])
        indicator['question_text'] = ' | '.join(indicator['texts'])
        del indicator['questions'], indicator['codes'], indicator['texts']
        indicators.append(indicator)
    
    # Sort by type
    type_order = {'sensitivity': 1, 'adaptation': 2, 'exposure': 3, 'unknown': 4}
    indicators.sort(key=lambda x: type_order.get(x.get('indicator_type', '').lower(), 4))
    
    logger.info(f"Built {len(indicators)} unique indicators")
    return indicators

def create_excel(survey_name, indicators, bucket):
    """Create Excel file"""
    logger.info("Creating Excel file")
    session_id = f"{datetime.now().strftime('%Y%m%d_%H%M%S')}_{str(uuid.uuid4())[:8]}"
    
    # Find Excel file
    excel_key = f"documents/general-data-source/acra/{survey_name}.xlsx"
    try:
        s3.head_object(Bucket=bucket, Key=excel_key)
    except:
        base_name = "_".join(survey_name.split('_')[:3])
        response = s3.list_objects_v2(Bucket=bucket, Prefix="documents/general-data-source/acra/")
        excel_key = None
        for pattern in [base_name, '2024_survey_en']:
            for obj in response.get('Contents', []):
                if obj['Key'].endswith('.xlsx') and pattern in obj['Key']:
                    excel_key = obj['Key']
                    break
            if excel_key: break
        if not excel_key:
            raise ValueError(f"Excel file not found for: {survey_name}")
    
    # Load workbook
    excel_obj = s3.get_object(Bucket=bucket, Key=excel_key)
    workbook = load_workbook(BytesIO(excel_obj['Body'].read()))
    sheet = next((workbook[name] for name in workbook.sheetnames 
                 if name.strip().upper() == 'INDICATORS'), None)
    if not sheet:
        raise ValueError("INDICATORS sheet not found")
    
    # Map columns
    columns = {}
    for col_idx, cell in enumerate(sheet[1], 1):
        if cell.value:
            header = str(cell.value).strip().lower()
            for excel_header, field_name in EXCEL_MAPPING.items():
                if excel_header.lower() == header:
                    columns[field_name] = col_idx
                    break
    
    if sheet.max_row > 1:
        for row in range(2, sheet.max_row + 1):
            for col in range(1, sheet.max_column + 1):
                sheet.cell(row=row, column=col).value = None
    
    for idx, indicator in enumerate(indicators, start=2):
        data = {
            'indicator_type': indicator.get('indicator_type', ''),
            'variable': indicator.get('indicator_code', ''),
            'abbreviation': indicator.get('abbreviation', ''),
            'variable_code': indicator.get('indicator_code', ''),
            'indicator_code': indicator.get('indicator_code', ''),
            'sdf_questions': indicator.get('sdf_questions_list', '').replace(', ', '\n'),
            'result_0': indicator.get('result_0', ''),
            'result_50': indicator.get('result_50', ''),
            'result_100': indicator.get('result_100', ''),
            'notes': indicator.get('question_text', '').replace(' | ', '\n').replace('? ', '?\n'),
            'weight_1': indicator.get('weight_1', ''),
            'weight_2': indicator.get('weight_2', ''),
            'weight_3': indicator.get('weight_3', '')
        }
        
        for field, value in data.items():
            if field in columns:
                if field.startswith('weight_') and value:
                    try: value = float(value) if '.' in str(value) else int(float(value))
                    except: pass
                cell = sheet.cell(row=idx, column=columns[field])
                cell.value = value
                
            from openpyxl.styles import Alignment
            cell.alignment = Alignment(vertical='top', wrap_text=True)
    
    # Save to S3
    output_key = f"sessions/{session_id}/output/{survey_name}_updated.xlsx"
    output_stream = BytesIO()
    workbook.save(output_stream)
    output_stream.seek(0)
    
    s3.put_object(Bucket=bucket, Key=output_key, Body=output_stream.getvalue(),
                  ContentType='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
    
    # Save metadata
    metadata = {
        "session_id": session_id, "survey_name": survey_name,
        "created_at": datetime.now().isoformat(),
        "files": {"updated_xlsx": output_key, "original_xlsx": excel_key},
        "summary": {"total_indicators": len(indicators), "indicators_inserted": len(indicators)}
    }
    
    s3.put_object(Bucket=bucket, Key=f"sessions/{session_id}/metadata.json",
                  Body=json.dumps(metadata, indent=2).encode('utf-8'), ContentType='application/json')
    
    return {
        "session_id": session_id, "updated_xlsx_key": output_key,
        "file_info": f"Created: {survey_name}_updated.xlsx with {len(indicators)} indicators",
        "processing_status": "completed", "indicators_count": len(indicators),
        "original_xlsx_key": excel_key
    }

def analyze_gaps(questions, current_indicators, templates):
    """Gap analysis"""
    question_vars = {var for q in questions for var in q['variables']}
    current_codes = {ind['code'] for ind in current_indicators}
    template_codes = {tpl['indicator_code'] for tpl in templates}
    
    return {
        'questions_without_indicators': list(question_vars - current_codes),
        'indicators_without_questions': list(current_codes - question_vars),
        'missing_vs_template': list(template_codes - current_codes),
        'extra_vs_template': list(current_codes - template_codes)
    }

def handler(event, context):
    """Main handler"""
    logger.info("=== Survey Analysis Started ===")
    
    survey_name = get_survey_name(event)
    bucket = os.environ.get('S3_BUCKET')
    
    # Check the API path to determine action
    api_path = event.get("apiPath", "/analyze")
    should_generate_excel = (api_path == "/generate")
    
    logger.info(f"API Path: {api_path}, Generate Excel: {should_generate_excel}")
    
    try:
        # Find files and extract data
        files = find_survey_files(bucket, survey_name)
        if not files: raise ValueError(f"No files found for: {survey_name}")
        
        questions = extract_questions(files, bucket)
        templates = extract_templates(files, bucket)
        current_indicators = extract_indicators(files, bucket)
        
        # Build indicators and create Excel
        final_indicators = build_indicators(questions, templates, current_indicators)
        gaps = analyze_gaps(questions, current_indicators, templates)
        
        if should_generate_excel:
            logger.info("🔄 Generating Excel file...")
            excel_info = create_excel(survey_name, final_indicators, bucket)
        else:
            logger.info("📊 Analysis only - no Excel generation")
            excel_info = {"message": "Analysis only - no file generated"}
        
        result = {
            "survey_name": survey_name,
            
            "mapped_questions": [
                {
                    "code": q["code"],
                    "question_text": q["text"],
                    "dax_name": q["dax_name"],
                    "climate_variables": q["variables"]
                }
                for q in questions
            ],
            
            "current_indicators": [
                {
                    "indicator_type": ind["type"],
                    "indicator_code": ind["code"],
                    "variable": ind["variable"],
                    "abbreviation": ind["abbreviation"],
                    "source_file": ind["file"]
                }
                for ind in current_indicators
            ],
            
            "final_indicators": [
                {
                    "indicator_code": ind["indicator_code"],
                    "indicator_type": ind["indicator_type"],
                    "status": ind["status"],
                    "mapped_questions": ind["sdf_questions_list"],
                    "abbreviation": ind["abbreviation"],
                    "context": ind["context"]
                }
                for ind in final_indicators
            ],
            
            "templates": [
                {
                    "indicator_code": tpl["indicator_code"],
                    "indicator_type": tpl["indicator_type"],
                    "context": tpl["context"],
                    "result_thresholds": {
                        "low": tpl["result_0"],
                        "medium": tpl["result_50"], 
                        "high": tpl["result_100"]
                    }
                }
                for tpl in templates
            ],
            
            "gap_analysis": {
                "questions_without_indicators": gaps["questions_without_indicators"],
                "indicators_without_questions": gaps["indicators_without_questions"],
                "missing_vs_template": gaps["missing_vs_template"],
                "extra_vs_template": gaps["extra_vs_template"]
            },
            
            "summary_statistics": {
                "total_files": len(files),
                "climate_indicators_count": len(current_indicators),
                "mapped_questions_count": len(questions),
                "formula_templates_count": len(templates),
                "final_indicators_count": len(final_indicators),
                "indicators_ready": len([e for e in final_indicators if e['status'] == 'READY_FOR_INDICATORS_PAGE']),
                "total_gaps": sum(len(v) for v in gaps.values())
            },
            
            "session_info": excel_info,
            "processing_status": "completed",
            "analysis_summary": f"Survey {survey_name} analyzed: {len(questions)} mapped questions, {len(current_indicators)} current indicators, {len(final_indicators)} final indicators built successfully."
        }

        
        logger.info(f"✅ Success: {len(final_indicators)} indicators. Excel: {should_generate_excel}")        
    except Exception as e:
        logger.error(f"❌ Failed: {str(e)}")
        result = {
            "survey_name": survey_name, "error": str(e), "processing_status": "failed",
            "summary": {"total_files": 0}, "gaps": {}, "session_info": {},
            "success_message": f"Analysis failed: {str(e)}"
        }
    
    return {
        "messageVersion": event.get("messageVersion"),
        "response": {
            "actionGroup": event.get("actionGroup"), "apiPath": event.get("apiPath"),
            "httpMethod": event.get("httpMethod"), "httpStatusCode": 200,
            "responseBody": {"application/json": {"body": json.dumps(result)}}
        },
        "sessionAttributes": event.get("sessionAttributes", {}),
        "promptSessionAttributes": event.get("promptSessionAttributes", {})
    }
