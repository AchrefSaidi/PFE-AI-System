import json
import os
import boto3
import logging
import csv
from io import StringIO
from typing import List, Dict, Tuple, Optional

logger = logging.getLogger()
logger.setLevel(logging.INFO)

s3 = boto3.client('s3')
bedrock = boto3.client('bedrock-agent-runtime')

# =============================================================================
# FIND AND READ SDF SURVEY QUESTIONS
# =============================================================================
def find_sdf_file(bucket: str, survey_name: str) -> str:
    """Find the actual SDF CSV file for a survey, handling different naming patterns."""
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
            logger.info(f"Found SDF file at: {pattern}")
            return pattern
        except:
            continue
    
    try:
        logger.info(f"Searching for SDF files matching: {survey_name}")
        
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
        logger.warning(f"Error searching for SDF files: {str(e)}")
    
    raise Exception(f"Could not find SDF CSV file for survey '{survey_name}'. "
                   f"Tried patterns: {possible_patterns}")

def read_sdf_questions(bucket: str, survey_name: str) -> str:
    """
    Reads the SDF CSV file and returns the raw content as text for the agent to analyze.
    
    Args:
        bucket: S3 bucket name
        survey_name: Survey name (without .csv extension)
        
    Returns:
        Raw CSV content as string
    """
    try:
        sdf_key = find_sdf_file(bucket, survey_name)
        logger.info(f"Reading SDF CSV from s3://{bucket}/{sdf_key}")
        response = s3.get_object(Bucket=bucket, Key=sdf_key)
        csv_content = response['Body'].read().decode('utf-8')
        
        # Count lines for logging
        line_count = len(csv_content.split('\n'))
        logger.info(f"Successfully loaded SDF file with {line_count} lines from {sdf_key}")
        
        return csv_content
        
    except Exception as e:
        logger.error(f"Failed to read SDF CSV: {str(e)}")
        raise Exception(f"Could not read survey file for '{survey_name}': {str(e)}")

# =============================================================================
# FETCH RAINFOREST ALLIANCE CERTIFICATION DOCUMENT
# =============================================================================
def fetch_rainforest_standards_text(kb_id: str) -> str:
    """
    Retrieves Rainforest Alliance certification standard content from the knowledge base.
    
    Args:
        kb_id: Knowledge base ID
        
    Returns:
        Combined text from RA certification documents
    """
    try:
        logger.info("Fetching Rainforest Alliance certification standards from knowledge base")
        
        # Query Rainforest Alliance standards
        query = "Rainforest Alliance Sustainable Agriculture Standard Farm Requirements certification compliance biodiversity soil water pest management worker welfare"
        
        response = bedrock.retrieve(
            knowledgeBaseId=kb_id,
            retrievalQuery={'text': query},
            retrievalConfiguration={
                'vectorSearchConfiguration': {
                    'numberOfResults': 20
                }
            }
        )
        
        # Extract text snippets from the response
        snippets = []
        for result in response.get('retrievalResults', []):
            content = result.get('content', {})
            text = content.get('text', '').strip()
            if text:
                snippets.append(text)
        
        # Combine all snippets into one text
        combined_standards = '\n\n---\n\n'.join(snippets)
        
        logger.info(f"Retrieved {len(snippets)} RA certification standard snippets")
        logger.info(f"Total standards text length: {len(combined_standards)} characters")
        
        return combined_standards
        
    except Exception as e:
        logger.error(f"Failed to fetch Rainforest Alliance standards: {str(e)}")
        return ""

# =============================================================================
# BUILD AGENT RESPONSE WITH DATA FOR ANALYSIS
# =============================================================================
def build_agent_response(event: dict, result: dict) -> dict:
    """
    Builds the response with data for the agent to analyze.
    
    Args:
        event: Original event from Bedrock
        result: Result dictionary to return
        
    Returns:
        Formatted response for Bedrock agent
    """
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
# LAMBDA HANDLER - DATA FETCHER ONLY
# =============================================================================
def handler(event, context):
    """
    Lambda handler that fetches data for the agent to analyze.
    The agent will do the actual thinking and compliance analysis.
    
    Args:
        event: Lambda event containing the survey name
        context: Lambda context
        
    Returns:
        Raw data for agent analysis (SDF questions + RA standards)
    """
    try:
        logger.info("Starting data fetch for DBI agent analysis")
        logger.info(f"Event: {json.dumps(event, default=str)}")
        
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
        
        logger.info(f"Fetching data for survey: {survey_name}")
        logger.info(f"Using bucket: {bucket}, knowledge base: {kb_id}")
        
        # Fetch SDF survey questions
        try:
            sdf_content = read_sdf_questions(bucket, survey_name)
        except Exception as e:
            logger.error(f"Error reading SDF survey: {str(e)}")
            return build_agent_response(event, {
                'status': 'ERROR',
                'error': f"Failed to read survey file: {str(e)}"
            })
        
        # Fetch Rainforest Alliance standards
        try:
            ra_standards_text = fetch_rainforest_standards_text(kb_id)
            if not ra_standards_text:
                logger.warning("No RA standards content retrieved")
        except Exception as e:
            logger.error(f"Error fetching RA standards: {str(e)}")
            ra_standards_text = ""
        
        # Return data for agent analysis
        result = {
            'status': 'DATA_READY',
            'survey_name': survey_name,
            'analysis_data': {
                'sdf_survey_content': sdf_content[:50000],
                'rainforest_alliance_standards': ra_standards_text[:50000],
                'instruction_for_agent': '''
Please analyze the provided SDF survey content against the Rainforest Alliance Sustainable Agriculture Standards.

ANALYSIS TASK:
1. Review the SDF survey questions (DAX names and question text)
2. Review the Rainforest Alliance certification requirements
3. Determine if the survey adequately covers RA certification requirements
4. Provide specific compliance assessment

COMPLIANCE CRITERIA:
- COMPLIANT: Survey covers key RA requirements (biodiversity, soil management, water conservation, pest management, worker welfare, etc.)
- NON_COMPLIANT: Survey lacks essential RA certification coverage
- PARTIAL: Survey covers some but not all critical RA areas

PROVIDE:
1. Overall compliance status (COMPLIANT/NON_COMPLIANT/PARTIAL)
2. Specific RA requirements that are covered by survey questions
3. Specific RA requirements that are missing from the survey
4. Recommendations for improving survey coverage
5. Confidence level in your assessment (HIGH/MEDIUM/LOW)

Be thorough and specific in your analysis.
'''
            }
        }
        
        logger.info(f"Data preparation complete for survey: {survey_name}")
        logger.info(f"SDF content length: {len(sdf_content)} characters")
        logger.info(f"RA standards length: {len(ra_standards_text)} characters")
        
        return build_agent_response(event, result)
        
    except Exception as e:
        logger.error(f"Unexpected error in handler: {str(e)}", exc_info=True)
        return build_agent_response(event, {
            'status': 'ERROR',
            'error': f"Unexpected error: {str(e)}"
        })
