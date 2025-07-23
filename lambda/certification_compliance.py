import json
import os
import boto3
import logging
from typing import List, Dict

logger = logging.getLogger()
logger.setLevel(logging.INFO)

s3 = boto3.client('s3')
bedrock = boto3.client('bedrock-agent-runtime')

def find_sdf_file(bucket: str, survey_name: str) -> str:
    """Find the SDF CSV file for a survey"""
    possible_patterns = [
        f"documents/survey-ds/{survey_name}.csv",
        f"documents/survey-ds/{survey_name}__SDF(FED).csv",
        f"documents/survey-ds/{survey_name}__SDF.csv",
        f"{survey_name}__SDF(FED).csv",
        f"{survey_name}__SDF.csv",
        f"{survey_name}.csv"
    ]
    
    for pattern in possible_patterns:
        try:
            s3.head_object(Bucket=bucket, Key=pattern)
            logger.info(f"Found SDF file: {pattern}")
            return pattern
        except:
            continue
    
    try:
        search_prefixes = ["documents/survey-ds/", "documents/", ""]
        
        for prefix in search_prefixes:
            response = s3.list_objects_v2(
                Bucket=bucket,
                Prefix=prefix,
                MaxKeys=1000
            )
            
            for obj in response.get('Contents', []):
                key = obj['Key']
                filename = key.split('/')[-1]
                
                if (survey_name in filename and 
                    ('SDF' in filename.upper() or filename.endswith('.csv')) and
                    filename.endswith('.csv')):
                    logger.info(f"Found matching SDF file: {key}")
                    return key
                    
    except Exception as e:
        logger.warning(f"Error searching SDF files: {str(e)}")
    
    raise Exception(f"Could not find SDF CSV file for survey '{survey_name}'")

def read_sdf_questions(bucket: str, survey_name: str) -> str:
    """Read SDF CSV file and return raw content"""
    try:
        sdf_key = find_sdf_file(bucket, survey_name)
        logger.info(f"Reading SDF CSV from s3://{bucket}/{sdf_key}")
        response = s3.get_object(Bucket=bucket, Key=sdf_key)
        csv_content = response['Body'].read().decode('utf-8')
        
        line_count = len(csv_content.split('\n'))
        logger.info(f"Loaded SDF file with {line_count} lines")
        
        return csv_content
        
    except Exception as e:
        logger.error(f"Failed to read SDF CSV: {str(e)}")
        raise Exception(f"Could not read survey file for '{survey_name}': {str(e)}")



def fetch_all_certification_standards(kb_id: str) -> str:
    """Retrieve certification standards from knowledge base"""
    try:
        logger.info("Fetching certification standards from knowledge base")
        
        response = bedrock.retrieve(
            knowledgeBaseId=kb_id,
            retrievalQuery={'text': 'certification standards requirements'},
            retrievalConfiguration={
                'vectorSearchConfiguration': {
                    'numberOfResults': 100,
                    'filter': {
                        'andAll': [
                            {'equals': {'key': 'agent_type', 'value': 'dbi'}},
                            {'equals': {'key': 'document_type', 'value': 'certification'}}
                        ]
                    }
                }
            }
        )
        
        all_snippets = []
        
        for result in response.get('retrievalResults', []):
            content = result.get('content', {})
            text = content.get('text', '').strip()
            
            if text and text not in all_snippets:
                all_snippets.append(text)
        
        # Fallback: try broader query if no filtered results
        if not all_snippets:
            logger.warning("No results with metadata filters, attempting broader query")
            fallback_response = bedrock.retrieve(
                knowledgeBaseId=kb_id,
                retrievalQuery={'text': 'organic certification standards'},
                retrievalConfiguration={
                    'vectorSearchConfiguration': {
                        'numberOfResults': 100
                    }
                }
            )
            
            for result in fallback_response.get('retrievalResults', []):
                content = result.get('content', {})
                text = content.get('text', '').strip()
                if text and text not in all_snippets:
                    all_snippets.append(text)
        
        combined_standards = '\n\n'.join(all_snippets)
        logger.info(f"Retrieved {len(all_snippets)} certification documents, total content: {len(combined_standards)} characters")
        
        return combined_standards
        
    except Exception as e:
        logger.error(f"Failed to fetch certification standards: {str(e)}")
        return ""
    


def build_agent_response(event: dict, result: dict) -> dict:
    """Build response for Bedrock agent"""
    return {
        "messageVersion": "1.0",
        "response": {
            "actionGroup": event.get("actionGroup", "CertificationCompliance"),
            "apiPath": event.get("apiPath", "/checkCompliance"),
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
    """Lambda handler for multi-certification analysis"""
    try:
        logger.info("Starting multi-certification data fetch")
        
        request_body = event.get('requestBody', {})
        content = request_body.get('content', {})
        app_json = content.get('application/json', {})
        properties = app_json.get('properties', [])
        
        # Get survey_name
        survey_name = None
        for prop in properties:
            if prop.get('name') == 'survey_name':
                survey_name = prop.get('value', '').strip()
                break
        
        if not survey_name:
            error_msg = "survey_name is required in the request"
            logger.error(error_msg)
            return build_agent_response(event, {
                'status': 'ERROR',
                'error': error_msg
            })
        
        # Get environment variables
        bucket = os.environ.get('S3_BUCKET')
        kb_id = os.environ.get('KNOWLEDGE_BASE_ID')
        
        if not bucket or not kb_id:
            error_msg = "Missing required environment variables (S3_BUCKET or KNOWLEDGE_BASE_ID)"
            logger.error(error_msg)
            return build_agent_response(event, {
                'status': 'ERROR',
                'error': error_msg
            })
        
        logger.info(f"Processing survey: {survey_name}")
        
        try:
            sdf_content = read_sdf_questions(bucket, survey_name)
        except Exception as e:
            logger.error(f"Error reading SDF survey: {str(e)}")
            return build_agent_response(event, {
                'status': 'ERROR',
                'error': f"Failed to read survey file: {str(e)}"
            })
        
        try:
            all_certification_standards = fetch_all_certification_standards(kb_id)
            if not all_certification_standards:
                logger.warning("No certification standards content retrieved")
        except Exception as e:
            logger.error(f"Error fetching certification standards: {str(e)}")
            all_certification_standards = ""
        
        result = {
            'status': 'DATA_READY',
            'survey_name': survey_name,
            'analysis_data': {
                'sdf_survey_content': sdf_content,
                'certification_standards': all_certification_standards,
                'instruction_for_agent': '''
Analyze the SDF survey content against ALL available certification standards.

ANALYSIS TASK:
1. Review the SDF survey questions and content
2. Review ALL certification standards provided
3. Determine which certifications the survey could support
4. Provide compliance assessment for each relevant certification

FOR EACH RELEVANT CERTIFICATION, PROVIDE:
1. Compliance Status: COMPLIANT / PARTIAL / NON_COMPLIANT
2. Coverage Analysis: Which requirements are addressed
3. Missing Requirements: Critical gaps
4. Confidence Level: HIGH / MEDIUM / LOW

FINAL RECOMMENDATIONS:
- Which certifications this survey is best suited for
- Priority improvements for multi-certification coverage
- Survey strengths and weaknesses across standards

Focus on practical, actionable insights for producers seeking certification.
'''
            }
        }
        
        logger.info(f"Data preparation complete for survey: {survey_name}")
        
        return build_agent_response(event, result)
        
    except Exception as e:
        logger.error(f"Unexpected error: {str(e)}", exc_info=True)
        return build_agent_response(event, {
            'status': 'ERROR',
            'error': f"Unexpected error: {str(e)}"
        })
