import json
import os
import boto3
import logging
import uuid
from io import BytesIO
from datetime import datetime
from typing import List
from botocore.exceptions import ClientError  # <-- Add this line

logger = logging.getLogger()
logger.setLevel(logging.INFO)

s3 = boto3.client('s3')
bedrock = boto3.client('bedrock-agent-runtime')

try:
    from openpyxl import load_workbook
    from openpyxl.styles import Font, PatternFill, Alignment, Border, Side
except ImportError as e:
    logger.error(f"Failed to import openpyxl: {str(e)}")
    raise ImportError("openpyxl library required")

# =============================================================================
# UTILITY FUNCTIONS
# =============================================================================




# =============================================================================
# EXCEL OPERATIONS
# =============================================================================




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

def create_compliance_sheet(workbook, compliance_analysis: str, language: str = 'en'):
    """Create a dedicated compliance analysis sheet"""
    
    # Create new sheet with localized name
    sheet_name = "Análisis de Cumplimiento" if language == 'es' else "Compliance Analysis"
    
    # Remove existing compliance sheet if it exists
    if sheet_name in workbook.sheetnames:
        workbook.remove(workbook[sheet_name])
    
    # Find indicators sheet to place compliance sheet after it
    indicators_sheet_index = 0
    for idx, sheet in enumerate(workbook.worksheets):
        if sheet.title.lower() in ['indicadores', 'indicators']:
            indicators_sheet_index = idx + 1
            break
    
    compliance_sheet = workbook.create_sheet(sheet_name, indicators_sheet_index)
    
    # Set up title and content formatting
    title_font = Font(name='Arial', size=16, bold=True, color='FFFFFF')
    normal_font = Font(name='Arial', size=11)
    
    # Title row with blue background
    compliance_sheet['A1'] = "CERTIFICATION COMPLIANCE ANALYSIS" if language == 'en' else "ANÁLISIS DE CUMPLIMIENTO DE CERTIFICACIÓN"
    compliance_sheet['A1'].font = title_font
    compliance_sheet['A1'].fill = PatternFill(start_color='366092', end_color='366092', fill_type='solid')
    compliance_sheet['A1'].alignment = Alignment(horizontal='center', vertical='center')
    
    # Merge title across columns A-D
    compliance_sheet.merge_cells('A1:D1')
    compliance_sheet.row_dimensions[1].height = 30
    
    # Main analysis content starting from row 3 (no metadata rows)
    compliance_sheet['A3'] = compliance_analysis
    compliance_sheet['A3'].font = normal_font
    compliance_sheet['A3'].alignment = Alignment(vertical='top', wrap_text=True, horizontal='left')
    
    # Merge analysis across columns for better readability
    compliance_sheet.merge_cells('A3:D3')
    
    # Set column widths for optimal readability
    compliance_sheet.column_dimensions['A'].width = 30
    compliance_sheet.column_dimensions['B'].width = 40
    compliance_sheet.column_dimensions['C'].width = 30
    compliance_sheet.column_dimensions['D'].width = 30
    
    # Set row height for analysis content
    lines = compliance_analysis.count('\n') + 1
    estimated_height = max(lines * 15, 400)
    compliance_sheet.row_dimensions[3].height = estimated_height
    
    # Add borders to the content area
    thin_border = Border(
        left=Side(style='thin'),
        right=Side(style='thin'),
        top=Side(style='thin'),
        bottom=Side(style='thin')
    )
    
    for row in range(1, 8):
        for col in range(1, 5):
            compliance_sheet.cell(row=row, column=col).border = thin_border
    
    logger.info(f"✅ Created '{sheet_name}' sheet with comprehensive compliance analysis")

# =============================================================================
# V2 RICH ANALYSIS PARSING
# =============================================================================

def parse_rich_compliance(compliance_detailed: str) -> str:
    """Parse and format rich compliance data from DBI agent analysis"""
    analysis_parts = []
    
    try:
        # Parse structured compliance data: CERT_NAME|STATUS|SCORE|STRENGTHS|GAPS||...
        for cert_data in compliance_detailed.split('||'):
            if cert_data.strip():
                parts = cert_data.split('|')
                if len(parts) >= 5:
                    cert_name, status, score, strengths, gaps = parts[:5]
                    
                    # Format certification analysis professionally
                    analysis_parts.append(f"### {cert_name.replace('_', ' ').title()}")
                    analysis_parts.append(f"- **Compliance Status**: {status}")
                    analysis_parts.append(f"- **Coverage Score**: {score}/10")
                    
                    if strengths and strengths.strip():
                        strength_list = [s.strip() for s in strengths.split(',') if s.strip()]
                        analysis_parts.append(f"- **Covered Requirements**: {', '.join(strength_list)}")
                    
                    if gaps and gaps.strip():
                        gap_list = [g.strip() for g in gaps.split(',') if g.strip()]
                        analysis_parts.append(f"- **Missing Requirements**: {', '.join(gap_list)}")
                    
                    analysis_parts.append("")
        
        if not analysis_parts:
            analysis_parts = ["No detailed compliance data available - run DBI agent analysis first"]
            
    except Exception as e:
        logger.error(f"Error parsing compliance data: {str(e)}")
        analysis_parts = ["Error parsing compliance analysis"]
    
    return "\n".join(analysis_parts)

def parse_rich_questions(questions_detailed: str) -> str:
    """Parse and format rich question data from DBI agent recommendations"""
    questions_parts = []
    gap_counter = 1
    
    try:
        # Parse structured question data: GAP|CERT|QUESTION_TEXT|TYPE|OPTIONS|DAX|REQUIRED||...
        for question_data in questions_detailed.split('||'):
            if question_data.strip():
                parts = question_data.split('|')
                if len(parts) >= 7:
                    gap, cert, text, q_type, options, dax, required = parts[:7]
                    
                    # Format question details professionally
                    questions_parts.append(f"### GAP {gap_counter}: {gap}")
                    questions_parts.append(f"**CERTIFICATION**: {cert}")
                    questions_parts.append(f"**MISSING REQUIREMENT**: Enhanced {gap.lower()} documentation and monitoring")
                    questions_parts.append("")
                    questions_parts.append(f"**RECOMMENDED QUESTION:**")
                    questions_parts.append(f"- **Text**: {text}")
                    questions_parts.append(f"- **Type**: {q_type}")
                    
                    if options and options.strip():
                        formatted_options = options.replace(';', '; ')
                        questions_parts.append(f"- **Options**: {formatted_options}")
                    
                    questions_parts.append(f"- **DAX Name**: {dax}")
                    questions_parts.append(f"- **Required**: {required}")
                    questions_parts.append("")
                    gap_counter += 1
        
        if not questions_parts:
            questions_parts = ["No detailed question recommendations available - run DBI generateQuestions action first"]
            
    except Exception as e:
        logger.error(f"Error parsing questions data: {str(e)}")
        questions_parts = ["Error parsing question recommendations"]
    
    return "\n".join(questions_parts)

def parse_implementation_guidance(implementation_guidance: str) -> str:
    """Parse and format implementation guidance from DBI agent"""
    guidance_parts = []
    
    try:
        # Parse structured guidance: PRIORITY_1:areas|PRIORITY_2:areas|INTEGRATION:notes|TRAINING:notes
        for guidance_item in implementation_guidance.split('|'):
            if ':' in guidance_item:
                key, value = guidance_item.split(':', 1)
                
                if key.startswith('PRIORITY_'):
                    priority_num = key.replace('PRIORITY_', '')
                    guidance_parts.append(f"**Priority {priority_num}**: {value}")
                elif key == 'INTEGRATION':
                    guidance_parts.append(f"**Integration**: {value}")
                elif key == 'TRAINING':
                    guidance_parts.append(f"**Training**: {value}")
                else:
                    guidance_parts.append(f"**{key.title()}**: {value}")
        
        if not guidance_parts:
            guidance_parts = ["Standard implementation approach recommended"]
            
    except Exception as e:
        logger.error(f"Error parsing implementation guidance: {str(e)}")
        guidance_parts = ["Follow standard implementation practices"]
    
    return "\n".join(guidance_parts)

def generate_rich_analysis(
    compliance_detailed: str,
    questions_detailed: str, 
    implementation_guidance: str,
    language: str = 'en'
) -> str:
    """Generate analysis for Excel based on DBI agent output"""
    
    analysis = []
    
    # Header
    if language == 'es':
        analysis.extend([
            "ANÁLISIS DE CUMPLIMIENTO DE CERTIFICACIÓN",
            "=" * 80,
            ""
        ])
    else:
        analysis.extend([
            "CERTIFICATION COMPLIANCE ANALYSIS",
            "=" * 80,
            ""
        ])
    
    # Compliance Assessment
    if language == 'es':
        analysis.extend([
            "EVALUACIÓN DE CUMPLIMIENTO",
            "-" * 40,
        ])
    else:
        analysis.extend([
            "COMPLIANCE ASSESSMENT",
            "-" * 40,
        ])
    
    if compliance_detailed and compliance_detailed.strip():
        analysis.append(parse_rich_compliance(compliance_detailed))
    else:
        analysis.append("Detailed compliance assessment will be available after DBI agent analysis.")
    
    analysis.append("")
    
    # Question Recommendations
    if language == 'es':
        analysis.extend([
            "RECOMENDACIONES ESPECÍFICAS DE PREGUNTAS",
            "-" * 40,
        ])
    else:
        analysis.extend([
            "SPECIFIC QUESTION RECOMMENDATIONS", 
            "-" * 40,
        ])
    
    if questions_detailed and questions_detailed.strip():
        analysis.append(parse_rich_questions(questions_detailed))
    else:
        analysis.append("Detailed question recommendations will be available after DBI generateQuestions action.")
    
    analysis.append("")
    
    # Implementation Guidance
    if implementation_guidance and implementation_guidance.strip():
        if language == 'es':
            analysis.extend([
                "GUÍA DE IMPLEMENTACIÓN",
                "-" * 40,
                parse_implementation_guidance(implementation_guidance),
                ""
            ])
        else:
            analysis.extend([
                "IMPLEMENTATION GUIDANCE",
                "-" * 40,
                parse_implementation_guidance(implementation_guidance),
                ""
            ])
    
    return "\n".join(analysis)

def generate_basic_compliance_analysis(survey_name: str, certifications: List[str]) -> str:
    """Generate basic compliance analysis if detailed DBI data is not available"""
    try:
        logger.info("Generating basic compliance analysis as fallback")
        cert_list = ", ".join(certifications) if certifications else "Multiple Standards"
        
        analysis = f"""## BASIC COMPLIANCE ANALYSIS
Survey: {survey_name}
Certifications: {cert_list}

### Survey Overview
- Analysis generated: {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}

### Compliance Status
- Status: Basic analysis - detailed assessment available through DBI agent
- Recommendation: Use full DBI agent workflow for comprehensive analysis

### Next Steps
- Run complete compliance check through DBI agent
- Generate specific question recommendations
- Implement identified improvements"""

        return analysis
        
    except Exception as e:
        logger.error(f"Error generating basic analysis: {str(e)}")
        return f"Basic compliance analysis for {survey_name} - {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}"

# =============================================================================
# EXCEL ENHANCEMENT WITH COMPLIANCE NOTES
# =============================================================================

def enhance_excel_with_compliance_notes(
    excel_s3_key: str, 
    survey_name: str, 
    certifications: List[str], 
    compliance_analysis: str,
    bucket: str
) -> str:
    """Enhance Excel with complete compliance analysis"""
        
    # Handle both S3 URI format (s3://bucket/key) and plain key format
    if excel_s3_key.startswith('s3://'):
        s3_key = '/'.join(excel_s3_key.split('/')[3:])  # Extract key from URI
    else:
        s3_key = excel_s3_key
    
    # Try to find the actual Excel file - handle filename variations
    try:
        language = detect_language_from_survey(survey_name)
        excel_obj = s3.get_object(Bucket=bucket, Key=s3_key)
    except ClientError as e:
        if e.response['Error']['Code'] == 'NoSuchKey':
            # Try with _model_first_compliance suffix
            if not s3_key.endswith('_model_first_compliance.xlsx'):
                s3_key_with_suffix = s3_key.replace('.xlsx', '_model_first_compliance.xlsx')
                logger.info(f"🔄 Trying alternative filename: {s3_key_with_suffix}")
                try:
                    excel_obj = s3.get_object(Bucket=bucket, Key=s3_key_with_suffix)
                    s3_key = s3_key_with_suffix  # Update the key for later use
                except ClientError:
                    raise Exception(f"Excel file not found at {s3_key} or {s3_key_with_suffix}")
            else:
                raise Exception(f"Excel file not found at {s3_key}")
        else:
            raise
    workbook = load_workbook(BytesIO(excel_obj['Body'].read()))
    create_compliance_sheet(workbook, compliance_analysis, language)
    output_key = s3_key
    
    logger.info(f"Update {s3_key} in-place")
    save_workbook(workbook, bucket, output_key)
    import re
    session_match = re.search(r'sessions/([^/]+)/', s3_key)
    if session_match:
        session_id = session_match.group(1)
    else:
        session_id = survey_name
    
    # Save metadata
    save_enhancement_metadata(bucket, session_id, survey_name, s3_key, output_key, certifications, language)
    
    logger.info(f"Compliance analysis added to excel({language.upper()}): {output_key}")
    return output_key



def save_enhancement_metadata(
    bucket: str, 
    session_id: str, 
    survey_name: str, 
    original_excel_key: str, 
    enhanced_excel_key: str, 
    certifications: List[str],
    language: str = 'en'
):
    """Save enhancement metadata with language info"""
    metadata = {
        "session_id": session_id,
        "survey_name": survey_name,
        "language": language,
        "created_at": datetime.now().isoformat(),
        "files": {
            "original_excel": original_excel_key,
            "enhanced_excel": enhanced_excel_key
        },
        "certifications_analyzed": certifications,
        "enhancement_type": "compliance_analysis_v2",
        "summary": {
            "approach": "dbi_compliance_enhancement_v2",
            "processor": "excel_compliance_enhancer",
            "language_support": "bilingual_es_en",
            "rich_analysis": True
        }
    }
    
    s3.put_object(
        Bucket=bucket,
        Key=f"sessions/{session_id}/metadata.json",
        Body=json.dumps(metadata, indent=2).encode('utf-8'),
        ContentType='application/json'
    )

# =============================================================================
# LANGUAGE SUPPORT
# =============================================================================

def detect_language_from_survey(survey_name: str) -> str:
    """Detect survey language from name"""
    if '_es_' in survey_name.lower():
        logger.info("🌐 Language: ES (from survey name)")
        return 'es'
    elif '_en_' in survey_name.lower():
        logger.info("🌐 Language: EN (from survey name)")
        return 'en'
    
    # Default to English
    logger.info("🌐 Language: EN (default)")
    return 'en'


def get_parameter(event: dict, param_name: str, default=None):
    """Extract parameter from Bedrock agent event"""
    request_body = event.get('requestBody', {})
    content = request_body.get('content', {})
    app_json = content.get('application/json', {})
    properties = app_json.get('properties', [])
    
    for prop in properties:
        if prop.get('name') == param_name:
            value = prop.get('value')
            if value is not None:
                return value.strip() if isinstance(value, str) else value
    
    return default

def build_agent_response(event: dict, result: dict) -> dict:
    """Build response for Bedrock agent"""
    return {
        "messageVersion": "1.0",
        "response": {
            "actionGroup": event.get("actionGroup", "ExcelComplianceEnhancer"),
            "apiPath": event.get("apiPath", "/enhanceExcelWithCompliance"),
            "httpMethod": event.get("httpMethod", "POST"),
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
# LAMBDA HANDLER
# =============================================================================

def handler(event, context):
    """Lambda handler for Excel compliance"""
    try:
        logger.info("Starting Excel compliance")
        
        survey_name = get_parameter(event, 'survey_name')
        excel_s3_key = get_parameter(event, 'excel_s3_key')
        certifications_str = get_parameter(event, 'certifications', '')
        compliance_detailed = get_parameter(event, 'compliance_detailed', '')
        questions_detailed = get_parameter(event, 'questions_detailed', '')
        implementation_guidance = get_parameter(event, 'implementation_guidance', '')
        
        if not survey_name:
            return build_agent_response(event, {
                'status': 'ERROR',
                'error': 'survey_name is required'
            })
        
        if not excel_s3_key:
            return build_agent_response(event, {
                'status': 'ERROR',
                'error': 'excel_s3_key is required'
            })
        
        certifications = []
        if certifications_str:
            certifications = [cert.strip() for cert in certifications_str.split(',') if cert.strip()]
        
        bucket = os.environ.get('S3_BUCKET')
        language = detect_language_from_survey(survey_name)
        
        if compliance_detailed and questions_detailed:
            compliance_analysis = generate_rich_analysis(
                compliance_detailed,
                questions_detailed,
                implementation_guidance,
                language
            )
            logger.info("✅ Using detailed DBI agent analysis for Excel output")
        else:
            logger.warning("No detailed DBI analysis provided, generating basic analysis")
            compliance_analysis = generate_basic_compliance_analysis(survey_name, certifications)
        
        enhanced_excel_key = enhance_excel_with_compliance_notes(
            excel_s3_key=excel_s3_key,
            survey_name=survey_name,
            certifications=certifications,
            compliance_analysis=compliance_analysis,
            bucket=bucket
        )
        
        result = {
            'status': 'COMPLETED',
            'survey_name': survey_name,
            'enhanced_excel_s3_key': enhanced_excel_key,
            'file_info': f"File: {enhanced_excel_key.split('/')[-1]} has been updated in-place with comprehensive certification compliance analysis",
            'processing_status': 'completed',
            'approach': 'in_place_enhancement'
        }
        
        logger.info(f"✅ Excel compliance completed successfully")
        
        return build_agent_response(event, result)
        
    except Exception as e:
        logger.error(f"❌ Excel compliance failed: {str(e)}", exc_info=True)
        return build_agent_response(event, {
            'status': 'ERROR',
            'error': f"Enhancement failed: {str(e)}"
        })
