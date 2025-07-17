import json
import os
import boto3
import logging
import csv
import uuid
from io import StringIO, BytesIO
from datetime import datetime
from typing import Dict, List, Optional, Tuple, Set
import re

# =============================================================================
# CONFIGURATION
# =============================================================================

logger = logging.getLogger()
logger.setLevel(logging.INFO)

s3 = boto3.client('s3')

try:
    from openpyxl import load_workbook
    from openpyxl.styles import Alignment
except ImportError:
    raise ImportError("openpyxl library required")

INDICATOR_CODE_MAPPING = {
    'sensibilidad - EDAD': 'var_edad_plantas',
    'sensibilidad - EROSIÓN': 'var_riesgo_erosion_suelo',
    'sensibilidad - GENETICA': 'var_genetica_plantas',
    'sensibilidad - TEJIDO': 'var_rehabilitacion_tejido_prod',
    'sensibilidad - PRODUCTIVIDAD': 'var_productividad',
    'sensibilidad - INGRESOS': 'var_dependencia_economica_cafe',
    'sensibilidad - PLAGAS': 'var_plagenf',
    'adaptación - SOMBRA': 'var_densidad_sombra',
    'adaptación - COBERTURA': 'var_cobertura',
    'adaptación - MIP': 'var_mip',
    'adaptación - CAPACITACIÓN': 'var_capacitacion',
    'adaptación - SUPERFICIE': 'var_superficie_total',
    'adaptación - FERTILIDAD': 'var_fertilidad_suelo',
    'adaptación - RENOVACIÓN': 'var_renovacion_sostenible',
    'adaptación - POSTCOSECHA': 'var_postcosecha',
    'exposición - ALTITUD': 'var_altitud',
    'exposición - CIAT': 'var_CIAT',
    'calc - EDAD': 'gen_edad_plantas_prom_pond',
    'calc - TOLERANTE': 'gen_porcentaje_variedades_tolerantes_roya',
    'calc - PRODUCTIVIDAD': 'gen_productividad_por_hectarea_parcela',
    'calc - RENOVACION': 'gen_parcela_cafe_area_renovacion_porcentaje'
}

FIELD_PATTERNS = {
    'indicator_code': ['indicator_code', 'codigo variable', 'variable code', 'Codigo Variable', 'Variable code'],
    'questions_to_use': ['Questions to use', 'questions_to_use', 'Ejemplo de preguntas por usar'],
    'question_text': ['Text of the question*', 'text', 'Texto de la Pregunta *'],
    'code': ['Code*', 'code', 'Codigo *', 'codigo'],
    'dax_name': ['DAX Name', 'dax_name', 'nombre DAX']
}

FILE_TYPE_PATTERNS = {
    'SDF': ['__fed.csv', '__sdf(fed).csv'],
    'INDICATORS_MODEL': ['__modelo indicadores.csv', '__indicators model.csv'],
    'INDICATORS': ['__indicadores.csv', '__indicators.csv']
}

INVALID_CODES = [
    'codigo variable', 'variable code', 'indicator_code', 'header', 'codigo', 'variable', 'code', 'ejemplo', 'example'
]

DEFAULT_WEIGHTS = {'weight_1': 2, 'weight_2': 2, 'weight_3': 1}

MIN_RELEVANCE_SCORE = 0.3
MIN_REPLACE_SCORE = 0.6
MIN_CODE_LENGTH = 3

# =============================================================================
# UTILITIES
# =============================================================================

def safe_exec(func, default=None, msg="Operation failed"):
    """Safe execution with error handling"""
    try:
        return func()
    except Exception as e:
        logger.error(f"{msg}: {e}")
        return default

def get_field(row: Dict, field_patterns: List[str]) -> str:
    """Get field value using pattern matching"""
    for field in field_patterns:
        if field in row and row[field] and str(row[field]).strip():
            return str(row[field]).strip()
    return ''

def detect_language(files: List[Dict]) -> str:
    """Detect survey language"""
    for file_info in files:
        lang = file_info.get('metadata', {}).get('language')
        if lang:
            logger.info(f"🌐 Language: {lang.upper()}")
            return lang.lower()
    
    for file_info in files:
        filename = file_info.get('filename', '').lower()
        if '_es_' in filename:
            logger.info("🌐 Language: ES (from filename)")
            return 'es'
        elif '_en_' in filename:
            logger.info("🌐 Language: EN (from filename)")
            return 'en'
    
    logger.info("🌐 Language: EN (default)")
    return 'en'

def classify_file(filename: str) -> str:
    """Classify file type"""
    name_lower = filename.lower()
    for file_type, patterns in FILE_TYPE_PATTERNS.items():
        if any(pattern in name_lower for pattern in patterns):
            return file_type
    return 'OTHER'

def valid_indicator_code(code: str) -> bool:
    """Check if indicator code is valid"""
    if not code or len(code.strip()) < MIN_CODE_LENGTH:
        return False
    
    code_lower = code.lower().strip()
    
    if 'codigo' in code_lower and 'variable' in code_lower:
        return False
    
    return not any(pattern in code_lower for pattern in INVALID_CODES)

def map_code(excel_code: str) -> str:
    """Map Excel code to model code"""
    return INDICATOR_CODE_MAPPING.get(excel_code, excel_code)

def get_survey_name(event: Dict) -> str:
    """Extract survey name from event"""
    try:
        props = event.get("requestBody", {}).get("content", {}).get("application/json", {}).get("properties", [])
        return next((p.get("value") for p in props if p.get("name") == "survey_name"),
                   "2024_survey_en_0010g00001lQzcfAAC-3551826")
    except:
        return "2024_survey_en_0010g00001lQzcfAAC-3551826"

def is_generic_indicator(code: str) -> bool:
    """Check if indicator code is generic"""
    if not code:
        return False
    return code.startswith('gen_') or code.startswith('calc_')

def get_indicator_display_name(indicator_code: str) -> str:
    """Get display name for indicator"""
    for excel_code, model_code in INDICATOR_CODE_MAPPING.items():
        if model_code == indicator_code:
            return excel_code.upper()
    return indicator_code.upper()

# =============================================================================
# GENERIC ALTERNATIVES FUNCTIONS
# =============================================================================

def extract_formula_concepts(formula: str) -> Set[str]:
    """Tokenize a formula string into lowercase alphanumeric identifier tokens"""
    if not formula:
        return set()
    return set(re.findall(r'\b[a-z0-9_]+\b', formula.lower()))

def tokenize_code(code: str) -> Set[str]:
    """Tokenize any code-like string into identifier tokens"""
    return extract_formula_concepts(code)

def extract_generics_from_model(requirements: Dict) -> List[Dict]:
    """Extract generic indicators from model requirements"""
    generics = []
    
    for code, reqs in requirements.items():
        if is_generic_indicator(code):
            # Extract formula tokens from requirements
            formula_tokens = set()
            underlying_questions = []
            
            for req in reqs:
                if req.get('type') == 'single' and req.get('dax_name'):
                    underlying_questions.append(req['dax_name'])
                    formula_tokens.update(tokenize_code(req['dax_name']))
                elif req.get('type') == 'either_or':
                    for option in req.get('options', []):
                        underlying_questions.append(option)
                        formula_tokens.update(tokenize_code(option))
            
            generics.append({
                'generic_code': code,
                'underlying_questions': underlying_questions,
                'formula_tokens': formula_tokens,
                'display_name': get_indicator_display_name(code)
            })
    
    logger.info(f"🔧 Extracted {len(generics)} generic indicators from model")
    return generics

def check_generic_alternatives(action_plan: List[Dict], generic_indicators: List[Dict]) -> List[Dict]:
    """Check for generic alternatives and add them to action plan"""
    enhanced = []
    
    for action in action_plan:
        enhanced.append(action)
        
        if action['action'] in ('ADD', 'REPLACE'):
            req = action['model_requirement']
            req_tokens = tokenize_code(req)
            suggested = action.get('suggested_sdf', '')
            
            generic_alternatives = []
            
            # Check if agent already suggested a generic (HIGH confidence)
            if suggested.startswith(('gen_', 'calc_')):
                for generic in generic_indicators:
                    if generic['generic_code'] == suggested:
                        generic_alternatives.append({
                            'generic_code': suggested,
                            'confidence': 'HIGH',
                            'formula_tokens': generic['formula_tokens'],
                            'underlying_questions': generic['underlying_questions'],
                            'agent_found': True
                        })
                        break
            
            # Check other generics by token overlap (MEDIUM confidence)
            for generic in generic_indicators:
                if generic['generic_code'] == suggested:
                    continue  # Already handled above
                
                overlap = req_tokens & generic['formula_tokens']
                if len(overlap) / max(len(req_tokens), 1) >= MIN_RELEVANCE_SCORE:
                    generic_alternatives.append({
                        'generic_code': generic['generic_code'],
                        'confidence': 'MEDIUM',
                        'formula_tokens': generic['formula_tokens'],
                        'underlying_questions': generic['underlying_questions'],
                        'agent_found': False
                    })
            
            if generic_alternatives:
                enhanced[-1]['generic_alternatives'] = generic_alternatives
    
    return enhanced

# =============================================================================
# FILE OPERATIONS
# =============================================================================

def read_csv(bucket: str, key: str) -> List[Dict]:
    """Read CSV from S3"""
    return safe_exec(
        lambda: list(csv.DictReader(StringIO(s3.get_object(Bucket=bucket, Key=key)['Body'].read().decode('utf-8')))),
        default=[],
        msg=f"Failed to read CSV {key}"
    )

def find_files(bucket: str, survey_name: str) -> List[Dict]:
    """Find survey files"""
    try:
        response = s3.list_objects_v2(Bucket=bucket, Prefix='documents/')
        contents = response.get('Contents', [])
    except Exception as e:
        logger.error(f"S3 list error: {e}")
        return []
    
    files = []
    
    # Find files with metadata first
    for obj in contents:
        if obj['Key'].endswith('.metadata.json') and survey_name in obj['Key']:
            file_info = safe_exec(
                lambda: process_metadata(bucket, obj, survey_name),
                default=None
            )
            if file_info:
                files.append(file_info)
    
    # Fallback to find CSV files if no metadata found
    if not files:
        for obj in contents:
            if obj['Key'].endswith('.csv') and survey_name in obj['Key']:
                files.append({
                    'csv_key': obj['Key'],
                    'filename': obj['Key'].split('/')[-1],
                    'metadata': {},
                    'file_type': classify_file(obj['Key'].split('/')[-1])
                })
    
    logger.info(f"📁 Found {len(files)} survey files")
    return files

def process_metadata(bucket: str, obj: Dict, survey_name: str) -> Optional[Dict]:
    """Process metadata file"""
    metadata_obj = s3.get_object(Bucket=bucket, Key=obj['Key'])
    metadata = json.loads(metadata_obj['Body'].read().decode('utf-8'))
    csv_key = obj['Key'].replace('.metadata.json', '')
    
    s3.head_object(Bucket=bucket, Key=csv_key)
    return {
        'csv_key': csv_key,
        'filename': csv_key.split('/')[-1],
        'metadata': metadata.get('metadataAttributes', {}),
        'file_type': classify_file(csv_key.split('/')[-1])
    }

def find_excel(bucket: str, survey_name: str) -> Optional[str]:
    """Find Excel file"""
    excel_key = f"documents/general-data-source/acra/{survey_name}.xlsx"
    
    if safe_exec(lambda: s3.head_object(Bucket=bucket, Key=excel_key)):
        return excel_key
    
    # Search partial matches
    base_name = "_".join(survey_name.split('_')[:3])
    response = safe_exec(
        lambda: s3.list_objects_v2(Bucket=bucket, Prefix="documents/general-data-source/acra/"),
        default={'Contents': []}
    )
    
    for obj in response.get('Contents', []):
        if obj['Key'].endswith('.xlsx') and base_name in obj['Key']:
            return obj['Key']
    
    return None

# =============================================================================
# DATA EXTRACTION
# =============================================================================

def extract_requirements(files: List[Dict], bucket: str) -> Tuple[Dict, Dict]:
    """Extract model requirements and result columns"""
    model_files = [f for f in files if f['file_type'] == 'INDICATORS_MODEL']
    if not model_files:
        logger.warning("No INDICATORS_MODEL file found")
        return {}, {}
    
    language = detect_language(files)
    rows = read_csv(bucket, model_files[0]['csv_key'])
    requirements = {}
    result_data = {}
    
    for row in rows:
        if language == 'es':
            code = get_field(row, ['Codigo Variable', 'indicator_code'])
            questions_text = get_field(row, ['Ejemplo de preguntas por usar', 'Questions to use'])
            result_0 = get_field(row, ['No es sensible: 0 (0%)', 'Resultado 0 (0%)', 'No tiene capacidad: 0 (0%)', 'Nivel 1'])
            result_50 = get_field(row, ['Es sensible: 0.5 (50%)', 'Resultado 0.5 (50%)', 'Se puede adaptar: 0.5 (50%)', 'Nivel 2'])
            result_100 = get_field(row, ['Es MUY sensible: 1 (100%)', 'Resultado 1 (100%)', 'Se adapta MUY bien: 1 (100%)', 'Nivel 3'])
        else:
            code = get_field(row, ['indicator_code', 'Variable code', 'Codigo Variable'])
            questions_text = get_field(row, ['Questions to use', 'questions_to_use', 'Ejemplo de preguntas por usar'])
            result_0 = get_field(row, [
                'Not sensitive: 0 (0%)', 'No capacity: 0 (0%)', 'Level 1', 'Result 0 (0%)',
                'resultado 0 (0%)', 'Resultado 0 (0%)', 'No es sensible: 0 (0%)', 
                'No tiene capacidad: 0 (0%)', 'Nivel 1', 'Not sensitive', 'No capacity'
            ])
            result_50 = get_field(row, [
                'Sensitive: 0.5 (50%)', 'Can adapt: 0.5 (50%)', 'Level 2', 'Result 0.5 (50%)',
                'Result 50%', 'resultado 0.5 (50%)', 'resultado 0,5 (50%)', 'Resultado 0.5 (50%)',
                'Es sensible: 0.5 (50%)', 'Se puede adaptar: 0.5 (50%)', 'Nivel 2',
                'Sensitive', 'Can adapt'
            ])
            result_100 = get_field(row, [
                'VERY sensitive: 1 (100%)', 'Adapts VERY well: 1 (100%)', 'Level 3',
                'Very sensitive: 1 (100%)', 'Adapts very well: 1 (100%)', 
                'Result 1 (100%)', 'Result 100%', 'resultado 1 (100%)', 'Resultado 1 (100%)',
                'Es MUY sensible: 1 (100%)', 'Se adapta MUY bien: 1 (100%)', 'Nivel 3',
                'Very sensitive', 'Adapts very well', 'VERY sensitive', 'Adapts VERY well',
                'Level 3', 'Nivel 3'
            ])
        
        if not code or code == '----':
            continue
        
        if questions_text:
            requirements[code] = parse_questions(questions_text)
        
        if result_0 or result_50 or result_100:
            result_data[code] = {
                'result_0': result_0,
                'result_50': result_50,
                'result_100': result_100
            }
    
    logger.info(f"✅ Extracted {len(requirements)} model requirements, {len(result_data)} result columns")
    return requirements, result_data

def parse_questions(text: str) -> List[Dict]:
    """Parse model questions"""
    parts = [q.strip() for q in text.split(',') if q.strip()]
    questions = []
    
    for part in parts:
        if ' OR ' in part.upper() or ' or ' in part:
            options = [opt.strip() for opt in re.split(r'\s+OR\s+|\s+or\s+', part, flags=re.IGNORECASE) if opt.strip()]
            questions.append({
                'type': 'either_or',
                'options': options,
                'requirement': f"One of: {', '.join(options)}"
            })
        else:
            sub_requirements = None
            
            delimiters_to_try = [
                '\\r\\n',
                '\r\n',
                '\\n',
                '\n',
                ' \n ',
                '\r',
                '\\r',
            ]
            
            for delimiter in delimiters_to_try:
                if delimiter in part:
                    sub_requirements = [req.strip() for req in part.split(delimiter) if req.strip()]
                    if len(sub_requirements) > 1:
                        logger.info(f"🔧 SPLIT: Found {len(sub_requirements)} requirements using delimiter '{repr(delimiter)}'")
                        break
            
            if not sub_requirements or len(sub_requirements) == 1:
                sub_requirements = [part.strip()]
            
            # Add each sub-requirement as individual question
            for sub_req in sub_requirements:
                if sub_req:
                    questions.append({
                        'type': 'single',
                        'dax_name': sub_req,
                        'requirement': sub_req
                    })
    
    return questions

def extract_sdf_questions(files: List[Dict], bucket: str) -> List[Dict]:
    """Extract SDF questions"""
    sdf_files = [f for f in files if f['file_type'] == 'SDF']
    if not sdf_files:
        return []
    
    language = detect_language(files)
    rows = read_csv(bucket, sdf_files[0]['csv_key'])
    questions = []
    
    for i, row in enumerate(rows):
        # Language-specific extraction 
        if language == 'es':
            text = get_field(row, ['Texto de la Pregunta *', 'text'])
            code = get_field(row, ['Codigo *', 'codigo', 'code']) or f"ROW_{i}"
            dax_name = get_field(row, ['nombre DAX', 'dax_name'])
        else:
            text = get_field(row, ['Text of the question*', 'text', 'Texto de la Pregunta *'])
            code = get_field(row, ['Code*', 'code', 'Codigo *', 'codigo']) or f"ROW_{i}"
            dax_name = get_field(row, ['DAX Name', 'dax_name', 'nombre DAX'])
        
        if text and dax_name:
            mappings = [
                row.get(f'Variable {var_num}', '').strip() 
                for var_num in range(1, 6) 
                if row.get(f'Variable {var_num}', '').strip()
            ]
            
            questions.append({
                'code': code,
                'text': text,
                'dax_name': dax_name,
                'variable_mappings': mappings
            })
    
    logger.info(f"✅ Extracted {len(questions)} SDF questions")
    return questions

def extract_indicators(bucket: str, survey_name: str) -> List[Dict]:
    """Extract existing indicators from Excel"""
    excel_key = find_excel(bucket, survey_name)
    if not excel_key:
        raise ValueError(f"Excel file not found: {survey_name}")
    
    excel_obj = s3.get_object(Bucket=bucket, Key=excel_key)
    workbook = load_workbook(BytesIO(excel_obj['Body'].read()))
    
    sheet = find_sheet(workbook)
    headers = [cell.value for cell in sheet[1]]
    indicators = []
    
    for row_idx in range(2, sheet.max_row + 1):
        row_data = build_row(sheet, row_idx, headers)
        if row_data:
            indicators.append(row_data)
    
    logger.info(f"✅ Found {len(indicators)} valid indicators")
    return indicators

def find_sheet(workbook):
    """Find indicators sheet"""
    for name in ['INDICADORES', 'Indicadores', 'INDICATORS', 'Indicators']:
        if name in workbook.sheetnames:
            logger.info(f"📊 Using Excel sheet: {name}")
            return workbook[name]
    raise ValueError("INDICATORS sheet not found")

def build_row(sheet, row_idx: int, headers: List) -> Optional[Dict]:
    """Build row data from Excel"""
    data = {}
    
    # Store ALL fields with result column mapping
    for col_idx, header in enumerate(headers, 1):
        if header:
            value = sheet.cell(row=row_idx, column=col_idx).value
            original_header = str(header).strip()
            lower_header = original_header.lower()
            
            data[original_header] = value if value is not None else ''
            data[lower_header] = value if value is not None else ''
            
            # Result column mapping
            if any(pattern in lower_header for pattern in [
                'result 0 (0%)', 'not sensitive: 0 (0%)', 'no capacity: 0 (0%)', 'level 1',
                'resultado 0 (0%)', 'no es sensible', 'no tiene capacidad', 'nivel 1'
            ]):
                data['result_0'] = value if value is not None else ''
            elif any(pattern in lower_header for pattern in [
                'result 0.5 (50%)', 'result 0,5 (50%)', 'sensitive: 0.5 (50%)', 'can adapt: 0.5 (50%)', 'level 2',
                'resultado 0.5 (50%)', 'resultado 0,5 (50%)', 'es sensible', 'se puede adaptar', 'nivel 2'
            ]):
                data['result_50'] = value if value is not None else ''
            elif any(pattern in lower_header for pattern in [
                'result 1 (100%)', 'very sensitive: 1 (100%)', 'adapts very well: 1 (100%)', 'level 3',
                'resultado 1 (100%)', 'muy sensible', 'adapta muy bien', 'nivel 3'
            ]):
                data['result_100'] = value if value is not None else ''
            elif 'peso exposición 1' in lower_header or 'weight exposure 1' in lower_header:
                data['weight_1'] = value if value is not None else ''
            elif 'peso exposición 2' in lower_header or 'weight exposure 2' in lower_header:
                data['weight_2'] = value if value is not None else ''
            elif 'peso exposición 3' in lower_header or 'weight exposure 3' in lower_header:
                data['weight_3'] = value if value is not None else ''
    
    # Validate indicator code
    excel_code = get_field(data, FIELD_PATTERNS['indicator_code'])
    
    if not excel_code or not valid_indicator_code(excel_code):
        return None
    
    model_code = map_code(excel_code)
    data['excel_indicator_code'] = excel_code
    data['indicator_code'] = model_code
    
    return data

# =============================================================================
# AGENT PROCESSING
# =============================================================================

def get_agent_suggestions(event: Dict) -> List[Dict]:
    """Get agent suggestions from event"""
    return safe_exec(
        lambda: extract_suggestions(event),
        default=[],
        msg="Failed to parse agent suggestions"
    )

def extract_suggestions(event: Dict) -> List[Dict]:
    """Extract suggestions from event"""
    props = event.get("requestBody", {}).get("content", {}).get("application/json", {}).get("properties", [])
    
    for prop in props:
        if prop.get("name") == "agent_suggestions":
            raw_data = prop.get("value")
            logger.info(f"🤖 Processing agent suggestions")
            return parse_suggestions(raw_data)
    
    return []

def parse_suggestions(raw_data) -> List[Dict]:
    """Parse agent suggestions"""
    if isinstance(raw_data, list):
        return [normalize_suggestion(item) for item in raw_data if valid_suggestion(item)]
    
    if isinstance(raw_data, dict) and valid_suggestion(raw_data):
        return [normalize_suggestion(raw_data)]
    
    if not isinstance(raw_data, str):
        logger.warning("Unsupported agent data type")
        return []
    
    # Try JSON parsing
    try:
        parsed = json.loads(raw_data)
        if isinstance(parsed, list):
            suggestions = [normalize_suggestion(item) for item in parsed if valid_suggestion(item)]
            logger.info(f"🤖 Parsed {len(suggestions)} agent suggestions")
            return suggestions
        elif isinstance(parsed, dict) and valid_suggestion(parsed):
            return [normalize_suggestion(parsed)]
    except json.JSONDecodeError:
        pass
    
    # JavaScript object parsing 
    return parse_js_objects(raw_data)

def parse_js_objects(raw_data: str) -> List[Dict]:
    """Parse JavaScript object notation"""
    content = raw_data.strip()
    
    # Remove outer array brackets if present
    if content.startswith('[') and content.endswith(']'):
        content = content[1:-1]
    
    suggestions = []
    objects = []
    current_obj = ""
    brace_count = 0
    
    for char in content:
        current_obj += char
        if char == '{':
            brace_count += 1
        elif char == '}':
            brace_count -= 1
            if brace_count == 0:
                objects.append(current_obj.strip())
                current_obj = ""
    
    if current_obj.strip():
        objects.append(current_obj.strip())
    
    for i, obj_str in enumerate(objects):
        try:
            suggestion = parse_single_js_object(obj_str)
            if suggestion and valid_suggestion(suggestion):
                suggestions.append(normalize_suggestion(suggestion))
        except Exception as e:
            logger.error(f"Error parsing agent object {i+1}: {e}")
            continue
    
    logger.info(f"🤖 Successfully parsed {len(suggestions)} agent suggestions")
    return suggestions

def parse_single_js_object(obj_str: str) -> Dict:
    """Parse single JavaScript object"""
    suggestion = {}
    
    try:
        content = obj_str.strip()
        if content.startswith(','):
            content = content[1:].strip()
        if not content.startswith('{'):
            content = '{' + content
        if not content.endswith('}'):
            content = content + '}'
        
        content = content[1:-1].strip()
        
        pairs = []
        current_pair = ""
        paren_count = 0
        quote_count = 0
        in_value = False
        
        i = 0
        while i < len(content):
            char = content[i]
            
            if char == '"':
                quote_count += 1
            elif char == '=' and not in_value and quote_count % 2 == 0:
                in_value = True
                current_pair += char
            elif char == ',' and paren_count == 0 and quote_count % 2 == 0 and in_value:
                pairs.append(current_pair.strip())
                current_pair = ""
                in_value = False
            else:
                current_pair += char
                if char == '(':
                    paren_count += 1
                elif char == ')':
                    paren_count -= 1
            
            i += 1
        
        if current_pair.strip():
            pairs.append(current_pair.strip())
        
        # Parse each key=value pair
        for pair in pairs:
            if '=' not in pair:
                continue
                
            key, value = pair.split('=', 1)
            key = key.strip()
            value = value.strip().strip('"').strip("'")
            
            suggestion[key] = value
        
        return suggestion
        
    except Exception as e:
        logger.error(f"Error parsing single JS object: {e}")
        return {}

def valid_suggestion(suggestion: Dict) -> bool:
    """Check if suggestion is valid"""
    if not isinstance(suggestion, dict):
        return False
    
    has_indicator = bool(suggestion.get('indicator_code'))
    has_requirement = bool(suggestion.get('missing_requirement') or suggestion.get('model_requirement'))
    has_match = bool(suggestion.get('sdf_match') or suggestion.get('dax'))
    
    return has_indicator and (has_requirement or has_match)

def normalize_suggestion(suggestion: Dict) -> Dict:
    """Normalize suggestion"""
    normalized = {}
    
    if suggestion.get('indicator_code'):
        normalized['indicator_code'] = str(suggestion['indicator_code']).strip()
    
    missing_req = (suggestion.get('missing_requirement') or
                  suggestion.get('model_requirement') or 
                  suggestion.get('missing_model_requirement') or '')
    if missing_req:
        normalized['missing_requirement'] = str(missing_req).strip()
    
    # SDF match mapping
    sdf_match = (suggestion.get('sdf_match') or
                suggestion.get('dax') or 
                suggestion.get('suggested_sdf') or 
                suggestion.get('sdf_question') or '')
    if sdf_match:
        normalized['sdf_match'] = str(sdf_match).strip()
    
    # Action and metadata
    normalized['action'] = str(suggestion.get('action', 'ADD')).strip().upper()
    normalized['reasoning'] = str(suggestion.get('reasoning', '')).strip()
    
    try:
        normalized['score'] = float(suggestion.get('score', 0.5))
    except (ValueError, TypeError):
        normalized['score'] = 0.5
    
    return normalized

# =============================================================================
# COMPLIANCE ANALYSIS
# =============================================================================

def analyze_compliance(requirements: Dict, sdf_questions: List[Dict]) -> Dict:
    """Analyze compliance between requirements and SDF"""
    sdf_lookup = {q.get('dax_name', '').lower(): q 
                 for q in sdf_questions if q.get('dax_name')}
    
    analysis = {}
    skipped_generic_count = 0
    
    for code, reqs in requirements.items():
        if is_generic_indicator(code):
            skipped_generic_count += 1
            logger.info(f"⏭️ Skipping generic indicator: {code}")
            continue
            
        analysis[code] = check_indicator(code, reqs, sdf_lookup)
    
    logger.info(f"✅ Compliance analysis completed for {len(analysis)} indicators (skipped {skipped_generic_count} generic)")
    return analysis

def check_indicator(code: str, reqs: List[Dict], sdf_lookup: Dict) -> Dict:
    """Check compliance for single indicator"""
    matches = []
    missing = []
    met_count = 0
    
    for req in reqs:
        if check_requirement(req, sdf_lookup, matches, missing):
            met_count += 1
    
    total = len(reqs)
    score = met_count / total if total > 0 else 0
    
    return {
        'indicator_code': code,
        'model_requirements': reqs,
        'exact_matches': matches,
        'missing_requirements': missing,
        'compliance_score': score,
        'status': get_status(score)
    }

def check_requirement(req: Dict, sdf_lookup: Dict, matches: List, missing: List) -> bool:
    """Check single requirement"""
    if req['type'] == 'single':
        dax_name = req['dax_name']
        if dax_name.lower() in sdf_lookup:
            matches.append({
                'model_requirement': dax_name,
                'sdf_question': sdf_lookup[dax_name.lower()],
                'status': 'EXACT MATCH'
            })
            return True
        else:
            missing.append({
                'model_requirement': dax_name,
                'requirement_text': req['requirement'],
                'status': 'MISSING'
            })
            return False
    
    elif req['type'] == 'either_or':
        for option in req['options']:
            if option.lower() in sdf_lookup:
                matches.append({
                    'model_requirement': req['requirement'],
                    'sdf_question': sdf_lookup[option.lower()],
                    'status': f'EITHER/OR MET ({option})'
                })
                return True
        
        missing.append({
            'model_requirement': req['requirement'],
            'requirement_text': req['requirement'],
            'status': 'EITHER/OR MISSING'
        })
        return False
    
    return False

def get_status(score: float) -> str:
    """Get compliance status"""
    if score == 1.0:
        return 'FULLY_COMPLIANT'
    elif score > 0:
        return 'PARTIALLY_COMPLIANT'
    else:
        return 'NON_COMPLIANT'

def generate_summary(analysis: Dict) -> Dict:
    """Generate compliance summary"""
    total = len(analysis)
    counts = {'FULLY_COMPLIANT': 0, 'PARTIALLY_COMPLIANT': 0, 'NON_COMPLIANT': 0}
    
    for compliance in analysis.values():
        counts[compliance['status']] += 1
    
    total_missing = sum(len(c['missing_requirements']) for c in analysis.values())
    total_matches = sum(len(c['exact_matches']) for c in analysis.values())
    
    return {
        'total_indicators': total,
        'fully_compliant': counts['FULLY_COMPLIANT'],
        'partially_compliant': counts['PARTIALLY_COMPLIANT'],
        'non_compliant': counts['NON_COMPLIANT'],
        'total_exact_matches': total_matches,
        'total_missing_requirements': total_missing,
        'compliance_rate': counts['FULLY_COMPLIANT'] / total if total > 0 else 0
    }

# =============================================================================
# PROCESSING WITH AGENT SUGGESTIONS
# =============================================================================

def integrate_suggestions(analysis: Dict, suggestions: List[Dict]) -> Dict:
    """Integrate agent suggestions"""
    logger.info(f"🤖 Processing {len(suggestions)} agent suggestions")
    
    # Group suggestions by indicator
    grouped = {}
    for suggestion in suggestions:
        code = suggestion.get('indicator_code', '')
        if code and not is_generic_indicator(code):
            grouped.setdefault(code, []).append(suggestion)
    
    logger.info(f"🤖 Grouped suggestions for {len(grouped)} indicators")
    
    result = {}
    
    for code, compliance in analysis.items():
        if is_generic_indicator(code):
            continue
            
        result[code] = dict(compliance)
        indicator_suggestions = grouped.get(code, [])
        result[code]['action_plan'] = build_actions(
            compliance, 
            indicator_suggestions
        )
        
        if indicator_suggestions:
            logger.info(f"🤖 {code}: {len(indicator_suggestions)} suggestions -> {len(result[code]['action_plan'])} actions")
        elif compliance.get('missing_requirements'):
            logger.info(f"⚠️ {code}: No agent suggestions for {len(compliance['missing_requirements'])} missing requirements")
    
    return result

def build_actions(compliance: Dict, suggestions: List[Dict]) -> List[Dict]:
    """Build action plan"""
    actions = []
    
    # Keep exact matches
    for match in compliance['exact_matches']:
        actions.append({
            'action': 'KEEP',
            'model_requirement': match['model_requirement'],
            'current_sdf': match['sdf_question'].get('dax_name', ''),
            'reasoning': 'Exact match found in SDF - fully compliant',
            'status': match['status']
        })
    
    # Process missing requirements
    for missing in compliance['missing_requirements']:
        action = find_best_action(missing['model_requirement'], suggestions)
        if action:
            actions.append(action)
        else:
            # Add fallback action for unmatched requirements
            actions.append({
                'action': 'ADD',
                'model_requirement': missing['model_requirement'],
                'suggested_sdf': '',
                'reasoning': 'Model requirement missing - no agent suggestion found',
                'status': 'ADD TO SDF',
                'agent_analyzed': False
            })
    
    return actions

def find_best_action(requirement: str, suggestions: List[Dict]) -> Optional[Dict]:
    """Find best action for missing requirement"""
    if not suggestions:
        return None
    
    best_suggestion = None
    best_score = 0
    
    for suggestion in suggestions:
        agent_missing_req = suggestion.get('missing_requirement', '')
        
        if not agent_missing_req:
            continue
            
        # EXACT MATCH (highest priority)
        if requirement.strip() == agent_missing_req.strip():
            logger.info(f"🎯 EXACT MATCH: {requirement} == {agent_missing_req}")
            return {
                'action': suggestion.get('action', 'ADD').upper(),
                'model_requirement': requirement,
                'suggested_sdf': suggestion.get('sdf_match', ''),
                'score': suggestion.get('score', 1.0),
                'reasoning': f"Agent suggested: {suggestion.get('reasoning', 'Agent recommendation')}",
                'status': '🔄 REPLACE SUGGESTED' if suggestion.get('action', '').upper() == 'REPLACE' else '❓ ADD TO SDF',
                'confidence': suggestion.get('confidence', 'MEDIUM'),
                'agent_analyzed': True
            }
    
    # FALLBACK: only if no exact match found
    for suggestion in suggestions:
        agent_missing_req = suggestion.get('missing_requirement', '')
        
        if not agent_missing_req:
            continue
            
        requirement_match = False
        
        # Case-insensitive exact match
        if requirement.lower().strip() == agent_missing_req.lower().strip():
            requirement_match = True
            logger.info(f"🔍 CASE-INSENSITIVE MATCH: {requirement} ~= {agent_missing_req}")
        
        if not requirement_match:
            req_parts = set(part.strip().lower() for part in requirement.replace('_', ' ').split() if len(part.strip()) > 4)  # Increased threshold
            agent_parts = set(part.strip().lower() for part in agent_missing_req.replace('_', ' ').split() if len(part.strip()) > 4)
            
            if req_parts and agent_parts:
                similarity = len(req_parts & agent_parts) / len(req_parts | agent_parts)
                if similarity >= 0.8:
                    requirement_match = True
        
        if requirement_match:
            score = suggestion.get('score', 0)
            if score > best_score:
                best_score = score
                best_suggestion = suggestion
    
    if best_suggestion:
        action = best_suggestion.get('action', 'ADD')
        sdf_match = best_suggestion.get('sdf_match', '')
        reasoning = best_suggestion.get('reasoning', 'Agent recommendation')
        
        if action.upper() == 'REPLACE' and sdf_match and best_score >= MIN_REPLACE_SCORE:
            return {
                'action': 'REPLACE',
                'model_requirement': requirement,
                'suggested_sdf': sdf_match,
                'score': best_score,
                'reasoning': f"Agent suggested replacement: {reasoning}",
                'status': '🔄 REPLACE SUGGESTED',
                'confidence': best_suggestion.get('confidence', 'MEDIUM'),
                'agent_analyzed': True
            }
        else:
            return {
                'action': 'ADD',
                'model_requirement': requirement,
                'suggested_sdf': sdf_match if sdf_match else '',
                'score': best_score,
                'reasoning': f"Agent suggested: {reasoning}" if reasoning else "Agent recommendation",
                'status': '❓ ADD TO SDF',
                'agent_analyzed': True
            }
    
    logger.info(f"❌ NO MATCH: No agent suggestion found for requirement: {requirement}")
    return None

def get_existing_mappings(indicator_code: str, sdf_questions: List[Dict]) -> List[Dict]:
    """Get existing SDF mappings for indicator"""
    mappings = []
    variations = get_variations(indicator_code)
    
    for question in sdf_questions:
        var_mappings = question.get('variable_mappings', [])
        for mapping in var_mappings:
            if any(var in mapping for var in variations):
                mappings.append({
                    'dax_name': question['dax_name'],
                    'question_text': question['text'],
                    'mapped_via': mapping
                })
                break
    
    return mappings

def get_variations(code: str) -> List[str]:
    """Get indicator variations"""
    variations = [code]
    
    for excel_code, model_code in INDICATOR_CODE_MAPPING.items():
        if model_code == code:
            variations.append(excel_code)
            # Add translations
            if excel_code.startswith('sensibilidad'):
                variations.append(excel_code.replace('sensibilidad', 'sensitivity'))
            elif excel_code.startswith('adaptación'):
                variations.append(excel_code.replace('adaptación', 'adaptation'))
            elif excel_code.startswith('exposición'):
                variations.append(excel_code.replace('exposición', 'exposure'))
            break
    
    return variations

def build_indicators(analysis: Dict, existing: List[Dict],
                    result_data: Dict, sdf_questions: List[Dict],
                    requirements: Dict) -> List[Dict]:
    """Build indicators for Excel with generic alternatives"""
    indicators = []
    existing_lookup = {ind.get('indicator_code', ''): ind for ind in existing}
    
    # Extract generic indicators from model requirements
    generic_indicators = extract_generics_from_model(requirements)
    
    for code, compliance in analysis.items():
        if is_generic_indicator(code):
            continue
            
        indicator = build_indicator(code, compliance, existing_lookup, 
                                  result_data, sdf_questions, generic_indicators)
        indicators.append(indicator)
    
    # Add generic indicators
    for code in existing_lookup.keys():
        if is_generic_indicator(code):
            generic_indicator = build_generic_indicator(code, existing_lookup, result_data)
            indicators.append(generic_indicator)
    
    logger.info(f"📋 Built {len(indicators)} indicators")
    return indicators

def build_indicator(code: str, compliance: Dict, existing_lookup: Dict,
                   result_data: Dict, sdf_questions: List[Dict], 
                   generic_indicators: List[Dict]) -> Dict:
    """Build single indicator"""
    existing = existing_lookup.get(code, {})
    indicator = dict(existing)
    
    indicator['compliance_status'] = compliance['status']
    indicator['compliance_score'] = compliance['compliance_score']
    
    if code in result_data:
        model_results = result_data[code]
        
        for col_key in ['result_0', 'result_50', 'result_100']:
            model_value = model_results.get(col_key)
            existing_value = indicator.get(col_key)
            
            if model_value and (not existing_value or str(existing_value).strip() in ['', 'None', 'null']):
                indicator[col_key] = model_value
    
    for col_key in ['result_0', 'result_50', 'result_100']:
        if not indicator.get(col_key) or str(indicator.get(col_key)).strip() in ['', 'None', 'null']:
            fallback_value = get_best_result_value(indicator, col_key)
            if fallback_value:
                indicator[col_key] = fallback_value
    
    # Get existing SDF mappings
    mappings = get_existing_mappings(code, sdf_questions)
    
    # Add generic alternatives
    original_action_plan = compliance.get('action_plan', [])
    action_plan_with_generics = check_generic_alternatives(original_action_plan, generic_indicators)
    
    # Build SDF list and notes
    indicator['sdf_questions_list'] = build_sdf_list(mappings, action_plan_with_generics)
    indicator['notes'] = build_notes(compliance, action_plan_with_generics)
    
    indicator['display_indicator_code'] = existing.get('excel_indicator_code', code)
    apply_weights(indicator)
    
    return indicator

def build_generic_indicator(code: str, existing_lookup: Dict, result_data: Dict) -> Dict:
    """Build generic indicator with empty notes"""
    existing = existing_lookup.get(code, {})
    indicator = dict(existing)
    
    indicator['notes'] = ""
    indicator['compliance_status'] = 'GENERIC'
    indicator['compliance_score'] = None
    
    if code in result_data:
        model_results = result_data[code]
        for col_key in ['result_0', 'result_50', 'result_100']:
            model_value = model_results.get(col_key)
            if model_value and not indicator.get(col_key):
                indicator[col_key] = model_value
    
    indicator['display_indicator_code'] = existing.get('excel_indicator_code', code)
    apply_weights(indicator)
    
    return indicator

def build_notes(compliance: Dict, action_plan: List[Dict]) -> str:
    """Build compliance notes"""
    indicator_code = compliance.get('indicator_code', '')
    
    if is_generic_indicator(indicator_code):
        return ""
    
    notes_parts = []
    
    # Categorize actions
    seems_covered = [a for a in action_plan if a['action'] == 'KEEP' and ('EXACT MATCH' in a.get('status', '') or 'EITHER/OR MET' in a.get('status', ''))]
    needs_mapping = [a for a in action_plan if a['action'] == 'KEEP' and 'SEEMS CORRECT' in a.get('status', '')]
    agent_replacements = [a for a in action_plan if a['action'] == 'REPLACE' and a.get('agent_analyzed', False)]
    agent_additions = [a for a in action_plan if a['action'] == 'ADD' and a.get('agent_analyzed', False)]
    need_creation = [a for a in action_plan if a['action'] == 'ADD' and not a.get('agent_analyzed', False) and not a.get('generic_alternatives')]
    actions_with_generics = [a for a in action_plan if a.get('generic_alternatives')]
    
    indicator_name = get_indicator_display_name(indicator_code)
    
    # ✅ SEEMS COVERED CORRECTLY
    if seems_covered:
        notes_parts.extend([
            "✅SEEMS COVERED CORRECTLY",
            f"All CV Model questions for this indicator were found in the SDF and already correctly mapped"
        ])
        for action in seems_covered:
            notes_parts.append(f"\t•\t{action['model_requirement']}")
        notes_parts.append("")
    
    # 🔗 QUESTIONS FOUND, MAPPING NEEDED
    if needs_mapping:
        notes_parts.extend([
            "🔗QUESTIONS FOUND, MAPPING NEEDED",
            f"All CV Model questions for this indicator were found in the SDF, but they still need to be mapped. The DBI Advisor should fill in the Variable column in the SDF by selecting [{indicator_name}] for the following questions"
        ])
        for action in needs_mapping:
            notes_parts.append(f"\t•\t{action.get('current_sdf', action['model_requirement'])}")
        notes_parts.append("")
    
    # 🤖 AGENT ANALYSIS
    if agent_replacements or agent_additions:
        all_agent_analyzed = agent_replacements + agent_additions
        
        notes_parts.extend([
            "🤖AGENT ANALYSIS",
            "The SDF does not include all questions needed to accurately measure this indicator, but some existing questions could be replaced by more precise questions to align with the model",
            ""
        ])
        
        for action in all_agent_analyzed:
            model_req = action['model_requirement']
            suggested = action.get('suggested_sdf', '')
            reasoning = action.get('reasoning', '').replace('Agent suggested replacement: ', '').replace('Agent suggested: ', '')
            
            if suggested:
                notes_parts.append(f"{model_req} is missing; AGENT FOUND {suggested}")
                if reasoning:
                    notes_parts.append(reasoning)
                notes_parts.append("")
        
        if agent_replacements:
            first_action = agent_replacements[0]
            model_req = first_action['model_requirement']
            suggested = first_action.get('suggested_sdf', '')
            confidence = first_action.get('confidence', 'MEDIUM')
            score = first_action.get('score', 0)
            
            if suggested.startswith('gen_') or suggested.startswith('calc_'):
                notes_parts.append(f"RECOMMENDATION: ACRA Advisor should evaluate if {model_req} can be calculated using the generic indicator {suggested}. If that is not possible, {model_req} should be added to the SDF. Advise the DBI Advisor on which approach is most suitable so the DBI Advisor can update the SDF accordingly, and fill in the Variable column in the SDF by selecting [{indicator_name}]")
            else:
                notes_parts.append(f"RECOMMENDATION: ACRA Advisor should evaluate if {suggested} can replace {model_req} in the SDF. If that is not possible, {model_req} should be added to the SDF. Advise the DBI Advisor on which approach is most suitable so the DBI Advisor can update the SDF accordingly, and fill in the Variable column in the SDF by selecting [{indicator_name}]")
            
            notes_parts.append("")
            notes_parts.append(f"(Confidence: {confidence}, Score: {score:.0%})")
        elif agent_additions:
            notes_parts.append("RECOMMENDATION: The missing requirements should be added to the SDF as new questions.")
        
        notes_parts.append("")
    
    # RECOMMENDED GENERIC ALTERNATIVES
    if actions_with_generics:
        unique_generics = {}
        for action in actions_with_generics:
            generic_alts = action.get('generic_alternatives', [])
            for alt in generic_alts:
                generic_code = alt['generic_code']
                confidence = alt['confidence']
                underlying_questions = alt.get('underlying_questions', [])
                
                if generic_code not in unique_generics:
                    unique_generics[generic_code] = {
                        'confidence': confidence,
                        'requirements_count': len(underlying_questions)
                    }
        
        if unique_generics:
            notes_parts.extend([
                "RECOMMENDED GENERIC ALTERNATIVES",
                "These generic calculations include the exact requirements needed for this indicator:"
            ])
            
            for generic_code, info in unique_generics.items():
                req_count = info['requirements_count']
                confidence = info['confidence']
                notes_parts.append(f"  • {generic_code} ({confidence} confidence) - Covers {req_count} requirements")
            
            notes_parts.extend([
                "",
                "Note: ACRA expert needs to check the calculations of the generic alternatives",
                "",
                "💡 RECOMMENDATION: Consider generic calculation as it provides better coverage of requirements",
                ""
            ])
    
    # ⏸️ AGENT DID NOT ANALYZE
    if need_creation:
        notes_parts.extend([
            "⏸️AGENT DID NOT ANALYZE",
        ])
        for action in need_creation:
            requirements = action['model_requirement'].split('\n')
            for req in requirements:
                if req.strip():
                    notes_parts.append(f"\t•\t{req.strip()}")
        notes_parts.append("")
    
    # Build summary
    covered_count = len(seems_covered)
    mapping_count = len(needs_mapping)
    replacement_count = len(agent_replacements)
    agent_creation_count = len(agent_additions)
    generic_count = len([a for a in actions_with_generics])
    manual_count = len(need_creation)
    
    if any([covered_count, mapping_count, replacement_count, agent_creation_count, generic_count, manual_count]):
        summary_parts = []
        if covered_count > 0:
            summary_parts.append(f"{covered_count} Seems Covered Correctly")
        if mapping_count > 0:
            summary_parts.append(f"{mapping_count} Need Mapping")
        if replacement_count > 0:
            summary_parts.append(f"{replacement_count} Should be evaluated for replacement or creation")
        if agent_creation_count > 0:
            summary_parts.append(f"{agent_creation_count} Need Creation")
        if generic_count > 0:
            unique_count = len(unique_generics) if 'unique_generics' in locals() else generic_count
            summary_parts.append(f"{unique_count} Have Generic Alternatives")
        if manual_count > 0:
            summary_parts.append(f"{manual_count} Need Manual Review")
        
        notes_parts.append(f"SUMMARY: {', '.join(summary_parts)}")
    
    return '\n'.join(notes_parts)

def get_best_result_value(indicator: Dict, col_key: str) -> Optional[str]:
    """Get best available result value"""
    value = indicator.get(col_key)
    if value and str(value).strip() and str(value) not in ['None', 'null', '']:
        return str(value)
    
    alternative_fields = {
        'result_0': [
            'Result 0 (0%)', 'Not sensitive: 0 (0%)', 'No capacity: 0 (0%)', 'Level 1',
            'resultado 0 (0%)', 'Resultado 0 (0%)', 'No es sensible: 0 (0%)',
            'No tiene capacidad: 0 (0%)', 'Nivel 1', 'Not sensitive', 'No capacity'
        ],
        'result_50': [
            'Result 0.5 (50%)', 'Sensitive: 0.5 (50%)', 'Can adapt: 0.5 (50%)', 'Level 2',
            'resultado 0.5 (50%)', 'resultado 0,5 (50%)', 'Resultado 0.5 (50%)',
            'Es sensible: 0.5 (50%)', 'Se puede adaptar: 0.5 (50%)', 'Nivel 2',
            'Sensitive', 'Can adapt'
        ], 
        'result_100': [
            'Result 1 (100%)', 'VERY sensitive: 1 (100%)', 'Adapts VERY well: 1 (100%)', 'Level 3',
            'Very sensitive: 1 (100%)', 'Adapts very well: 1 (100%)', 'Result 100%',
            'resultado 1 (100%)', 'Resultado 1 (100%)', 'Es MUY sensible: 1 (100%)',
            'Se adapta MUY bien: 1 (100%)', 'Nivel 3', 'Very sensitive', 'Adapts very well', 
            'VERY sensitive', 'Adapts VERY well', 'Level 3', 'Nivel 3'
        ]
    }
    
    for alt_field in alternative_fields.get(col_key, []):
        alt_value = indicator.get(alt_field)
        if alt_value and str(alt_value).strip() and str(alt_value) not in ['None', 'null', '']:
            return str(alt_value)
    
    return None

def apply_weights(indicator: Dict):
    """Apply default weights"""
    for key, default in DEFAULT_WEIGHTS.items():
        if not indicator.get(key):
            indicator[key] = default

def build_sdf_list(mappings: List[Dict], actions: List[Dict]) -> str:
    """Build SDF questions list"""
    lines = [m['dax_name'] for m in mappings]
    
    existing_names = {m['dax_name'] for m in mappings}
    for action in actions:
        if action.get('action') == 'ADD':
            suggested = action.get('suggested_sdf', '')
            if suggested and suggested not in existing_names:
                lines.append(suggested)
    
    return '\n'.join(lines) if lines else "No SDF questions mapped to this indicator"

# =============================================================================
# EXCEL OPERATIONS
# =============================================================================

def create_excel(survey_name: str, indicators: List[Dict], bucket: str) -> Dict:
    """Create Excel file"""
    session_id = f"{datetime.now().strftime('%Y%m%d_%H%M%S')}_{str(uuid.uuid4())[:8]}"
    
    excel_key = find_excel(bucket, survey_name)
    excel_obj = s3.get_object(Bucket=bucket, Key=excel_key)
    workbook = load_workbook(BytesIO(excel_obj['Body'].read()))
    
    sheet = find_sheet(workbook)
    update_sheet(sheet, indicators)
    
    # Save to S3
    output_key = f"sessions/{session_id}/output/{survey_name}_model_first_compliance.xlsx"
    save_workbook(workbook, bucket, output_key)
    save_metadata(bucket, session_id, survey_name, output_key, excel_key, len(indicators))
    
    return {
        "session_id": session_id,
        "enhanced_xlsx_key": output_key,
        "file_info": f"Enhanced: {survey_name}_model_first_compliance.xlsx",
        "processing_status": "completed",
        "indicators_count": len(indicators),
        "original_xlsx_key": excel_key,
        "approach": "model_first_compliance"
    }

def update_sheet(sheet, indicators: List[Dict]):
    """Update worksheet with indicators"""
    columns = map_columns(sheet)
    
    for idx, indicator in enumerate(indicators, start=2):
        if idx > sheet.max_row:
            break
        update_row(sheet, idx, indicator, columns)

def map_columns(sheet) -> Dict:
    """Map Excel columns"""
    columns = {}
    
    for col_idx, cell in enumerate(sheet[1], 1):
        if cell.value:
            header = str(cell.value).strip().lower()
            
            # Column mapping
            if any(pattern in header for pattern in ['lista preguntas fed', 'sdf questions list', 'fed questions list']):
                columns['sdf_questions'] = col_idx
            elif any(pattern in header for pattern in ['notas', 'notes']):
                columns['notes'] = col_idx
            elif any(pattern in header for pattern in [
                'resultado 0 (0%)', 'result 0 (0%)', 'no es sensible', 'not sensitive', 
                'no tiene capacidad', 'no capacity', 'nivel 1', 'level 1'
            ]):
                columns['result_0'] = col_idx
            elif any(pattern in header for pattern in [
                'resultado 0.5 (50%)', 'resultado 0,5 (50%)', 'result 0.5 (50%)', 
                'es sensible', 'sensitive', 'se puede adaptar', 'can adapt',
                'nivel 2', 'level 2'
            ]):
                columns['result_50'] = col_idx
            elif any(pattern in header for pattern in [
                'resultado 1 (100%)', 'result 1 (100%)', 'muy sensible', 'very sensitive',
                'adapta muy bien', 'adapts very well', 'nivel 3', 'level 3'
            ]):
                columns['result_100'] = col_idx
            elif any(pattern in header for pattern in ['peso exposición 1', 'weight exposure 1']):
                columns['weight_1'] = col_idx
            elif any(pattern in header for pattern in ['peso exposición 2', 'weight exposure 2']):
                columns['weight_2'] = col_idx
            elif any(pattern in header for pattern in ['peso exposición 3', 'weight exposure 3']):
                columns['weight_3'] = col_idx
    
    return columns

def update_row(sheet, row_idx: int, indicator: Dict, columns: Dict):
    """Update single row"""
    if 'sdf_questions' in columns:
        update_cell(sheet, row_idx, columns['sdf_questions'], indicator.get('sdf_questions_list', ''))
    
    if 'notes' in columns:
        notes_value = indicator.get('notes', '')
        update_cell(sheet, row_idx, columns['notes'], notes_value)
        
        if notes_value:
            notes_col_letter = sheet.cell(row=1, column=columns['notes']).column_letter
            sheet.column_dimensions[notes_col_letter].width = 80
            
            lines = notes_value.count('\n') + 1
            estimated_wrapped_lines = max(lines, len(notes_value) // 80 + 1)
            height = max(estimated_wrapped_lines * 20, 120)
            sheet.row_dimensions[row_idx].height = height
    
    for col_key in ['result_0', 'result_50', 'result_100']:
        if col_key in columns:
            value = indicator.get(col_key)
            if not value or str(value).strip() in ['', 'None', 'null']:
                value = get_best_result_value(indicator, col_key)
            if value and str(value).strip() and str(value) not in ['None', 'null', '']:
                update_cell(sheet, row_idx, columns[col_key], str(value))
    
    for col_key in ['weight_1', 'weight_2', 'weight_3']:
        if col_key in columns:
            value = indicator.get(col_key, DEFAULT_WEIGHTS.get(col_key))
            if value:
                sheet.cell(row=row_idx, column=columns[col_key]).value = float(value)

def update_cell(sheet, row_idx: int, col_idx: int, value: str):
    """Update cell with alignment"""
    if value:
        cell = sheet.cell(row=row_idx, column=col_idx)
        cell.value = value
        cell.alignment = Alignment(vertical='top', wrap_text=True, horizontal='left')

def save_workbook(workbook, bucket: str, output_key: str):
    """Save workbook to S3"""
    stream = BytesIO()
    workbook.save(stream)
    stream.seek(0)
    
    s3.put_object(
        Bucket=bucket,
        Key=output_key,
        Body=stream.getvalue(),
        ContentType='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
    )

def save_metadata(bucket: str, session_id: str, survey_name: str, output_key: str, 
                 excel_key: str, count: int):
    """Save session metadata"""
    metadata = {
        "session_id": session_id,
        "survey_name": survey_name,
        "created_at": datetime.now().isoformat(),
        "files": {"enhanced_xlsx": output_key, "original_xlsx": excel_key},
        "summary": {"total_indicators": count, "approach": "model_first_compliance"}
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

def handle_analyze(survey_name: str, requirements: Dict, sdf_questions: List[Dict], 
                  existing: List[Dict], result_data: Dict) -> Dict:
    """Handle analyze request"""
    analysis = analyze_compliance(requirements, sdf_questions)
    
    # Prepare for agent
    missing_for_agent = []
    summary_for_agent = {}
    
    for code, compliance in analysis.items():
        if is_generic_indicator(code):
            continue
            
        summary_for_agent[code] = {
            'status': compliance['status'],
            'compliance_score': compliance['compliance_score'],
            'exact_matches': [
                {
                    'model_requirement': match['model_requirement'],
                    'sdf_dax_name': match['sdf_question'].get('dax_name', ''),
                    'status': '✅ KEEP'
                }
                for match in compliance['exact_matches']
            ],
            'missing_requirements': [
                {
                    'model_requirement': missing['model_requirement'],
                    'requirement_text': missing['requirement_text'],
                    'status': '❓ NEEDS ACTION'
                }
                for missing in compliance['missing_requirements']
            ]
        }
        
        # Extract missing for agent
        for missing in compliance['missing_requirements']:
            missing_for_agent.append({
                'indicator_code': code,
                'missing_requirement': missing['model_requirement'],
                'requirement_text': missing['requirement_text'],
                'status': missing['status']
            })
    
    return {
        "survey_name": survey_name,
        "approach": "model_first_compliance",
        "data_for_agent": {
            'compliance_analysis': summary_for_agent,
            'missing_requirements_needing_suggestions': missing_for_agent,
            'sdf_questions_for_analysis': sdf_questions,
            'compliance_summary': generate_summary(analysis)
        },
        "compliance_analysis": {
            "summary": generate_summary(analysis),
            "detailed_compliance": analysis,
            "missing_requirements_count": len(missing_for_agent)
        },
        "processing_status": "ready_for_compliance_agent_analysis"
    }

def handle_generate(event: Dict, survey_name: str, requirements: Dict, 
                   sdf_questions: List[Dict], existing: List[Dict], 
                   bucket: str, result_data: Dict) -> Dict:
    """Handle generate request"""
    suggestions = get_agent_suggestions(event)
    
    analysis = analyze_compliance(requirements, sdf_questions)
    with_suggestions = integrate_suggestions(analysis, suggestions)
    indicators = build_indicators(with_suggestions, existing, result_data, sdf_questions, requirements)
    excel_info = create_excel(survey_name, indicators, bucket)
    
    return {
        "survey_name": survey_name,
        "approach": "model_first_compliance",
        "summary": {
            "total_indicators": len(indicators),
            "compliance_summary": generate_summary(with_suggestions),
            "agent_suggestions_processed": len(suggestions),
            "description": "Model-first compliance analysis with action recommendations"
        },
        "session_info": excel_info,
        "processing_status": "completed"
    }

def build_response(event: Dict, result: Dict) -> Dict:
    """Build Lambda response"""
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
    """Main Lambda handler"""
    logger.info("🚀 SURVEY ANALYSIS")
    
    survey_name = get_survey_name(event)
    bucket = os.environ.get('S3_BUCKET')
    api_path = event.get("apiPath", "/analyze")
    
    logger.info(f"📋 Survey: {survey_name}, API: {api_path}")
    
    try:
        files = find_files(bucket, survey_name)
        if not files:
            raise ValueError(f"No files found for survey: {survey_name}")
        
        language = detect_language(files)
        
        sdf_questions = extract_sdf_questions(files, bucket)
        existing = extract_indicators(bucket, survey_name)
        requirements, result_data = extract_requirements(files, bucket)
        
        logger.info(f"📊 Data extracted: {len(requirements)} model requirements, "
                   f"{len(sdf_questions)} SDF questions, {len(existing)} indicators")
        
        if api_path == "/analyze":
            result = handle_analyze(survey_name, requirements, sdf_questions, existing, result_data)
        elif api_path == "/generate":
            result = handle_generate(event, survey_name, requirements, sdf_questions, existing, bucket, result_data)
        else:
            raise ValueError(f"Unknown API path: {api_path}")
        
        logger.info(f"✅ Processing completed successfully")
        
    except Exception as e:
        logger.error(f"❌ Analysis failed: {str(e)}")
        result = {
            "survey_name": survey_name,
            "error": str(e),
            "processing_status": "failed",
            "approach": "model_first_compliance"
        }
    
    return build_response(event, result)
