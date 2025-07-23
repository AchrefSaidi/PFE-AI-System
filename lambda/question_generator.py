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

def fetch_certification_requirements(kb_id: str, certification_gaps: List[str]) -> str:
    """Retrieve specific certification requirements for identified gaps"""
    try:
        logger.info(f"Fetching certification requirements for gaps: {certification_gaps}")
        
        # Create targeted queries based on the gaps identified
        gap_queries = []
        for gap in certification_gaps:
            gap_queries.extend([
                f"{gap} certification requirements standards",
                f"{gap} audit questions survey",
                f"{gap} compliance documentation"
            ])
        
        all_snippets = []
        
        for query in gap_queries:
            try:
                response = bedrock.retrieve(
                    knowledgeBaseId=kb_id,
                    retrievalQuery={'text': query},
                    retrievalConfiguration={
                        'vectorSearchConfiguration': {
                            'numberOfResults': 20,
                            'filter': {
                                'andAll': [
                                    {'equals': {'key': 'agent_type', 'value': 'dbi'}},
                                    {'equals': {'key': 'document_type', 'value': 'certification'}}
                                ]
                            }
                        }
                    }
                )
                
                for result in response.get('retrievalResults', []):
                    content = result.get('content', {})
                    text = content.get('text', '').strip()
                    
                    if text and text not in all_snippets:
                        all_snippets.append(text)
                        
            except Exception as e:
                logger.warning(f"Failed to query '{query[:50]}': {str(e)}")
                continue
        
        # Fallback: broader query if no filtered results
        if not all_snippets:
            logger.warning("No results with metadata filters, attempting broader query")
            fallback_response = bedrock.retrieve(
                knowledgeBaseId=kb_id,
                retrievalQuery={'text': 'certification organic standards'},
                retrievalConfiguration={
                    'vectorSearchConfiguration': {
                        'numberOfResults': 50
                    }
                }
            )
            
            for result in fallback_response.get('retrievalResults', []):
                content = result.get('content', {})
                text = content.get('text', '').strip()
                if text and text not in all_snippets:
                    all_snippets.append(text)
        
        logger.info(f"Retrieved {len(all_snippets)} certification requirement snippets")
        
        return '\n\n---\n\n'.join(all_snippets)
        
    except Exception as e:
        logger.error(f"Failed to fetch certification requirements: {str(e)}")
        return ""

def build_agent_response(event: dict, result: dict) -> dict:
    """Build response for Bedrock agent"""
    return {
        "messageVersion": "1.0",
        "response": {
            "actionGroup": event.get("actionGroup", "QuestionGenerator"),
            "apiPath": event.get("apiPath", "/generateQuestions"),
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

def handler(event, context):
    """Lambda handler for generating survey questions"""
    try:
        logger.info("Starting question generation")
        
        request_body = event.get('requestBody', {})
        content = request_body.get('content', {})
        app_json = content.get('application/json', {})
        properties = app_json.get('properties', [])
        
        # Get parameters
        survey_name = None
        certification_gaps = []
        
        for prop in properties:
            if prop.get('name') == 'survey_name':
                survey_name = prop.get('value', '').strip()
            elif prop.get('name') == 'certification_gaps':
                gaps_value = prop.get('value', '')
                if gaps_value:
                    certification_gaps = [gap.strip() for gap in gaps_value.split(',') if gap.strip()]
        
        if not survey_name:
            return build_agent_response(event, {
                'status': 'ERROR',
                'error': 'survey_name is required'
            })
        
        if not certification_gaps:
            return build_agent_response(event, {
                'status': 'ERROR',
                'error': 'certification_gaps is required'
            })
        
        bucket = os.environ.get('S3_BUCKET')
        kb_id = os.environ.get('KNOWLEDGE_BASE_ID')
        
        if not bucket or not kb_id:
            return build_agent_response(event, {
                'status': 'ERROR',
                'error': 'Missing S3_BUCKET or KNOWLEDGE_BASE_ID'
            })
        
        logger.info(f"Generating questions for survey: {survey_name}")
        logger.info(f"Certification gaps: {certification_gaps}")
        
        # Fetch current SDF structure
        try:
            sdf_content = read_sdf_questions(bucket, survey_name)
        except Exception as e:
            logger.error(f"Error reading SDF survey: {str(e)}")
            return build_agent_response(event, {
                'status': 'ERROR',
                'error': f"Failed to read survey file: {str(e)}"
            })
        
        # Fetch targeted certification requirements
        try:
            certification_requirements = fetch_certification_requirements(kb_id, certification_gaps)
            if not certification_requirements:
                logger.warning("No certification requirements retrieved")
        except Exception as e:
            logger.error(f"Error fetching certification requirements: {str(e)}")
            certification_requirements = ""
        
        result = {
            'status': 'DATA_READY',
            'survey_name': survey_name,
            'certification_gaps': certification_gaps,
            'generation_data': {
                'current_sdf_structure': sdf_content,
                'certification_requirements': certification_requirements,
                'instruction_for_agent': '''
Generate specific SDF survey questions to address the identified certification gaps.

QUESTION GENERATION TASK:
1. Review the current SDF survey structure and format
2. Review the certification requirements for the identified gaps
3. Generate new survey questions that address each gap
4. Follow SDF formatting conventions and field naming patterns

FOR EACH CERTIFICATION GAP, PROVIDE:
1. Gap Description: What requirement is missing
2. Proposed Questions: 1-3 specific survey questions
3. Question Details:
   - Question Text: Clear, farmer-friendly language
   - Question Type: Single choice, Multiple choice, Number, Text, Date
   - Answer Options: If applicable (for choice questions)
   - DAX Name: Following SDF naming conventions
   - Required: Yes/No

QUESTION DESIGN PRINCIPLES:
- Use clear, simple language that farmers can understand
- Follow existing SDF naming patterns for DAX names
- Consider cultural and regional context
- Ensure questions are audit-ready and verification-friendly
- Align with existing survey flow and structure

OUTPUT FORMAT:
For each gap, provide:
```
GAP: [Description of missing requirement]
CERTIFICATION: [Which certification(s) this addresses]

QUESTION 1:
- Text: [Question text]
- Type: [Question type]
- Options: [If applicable]
- DAX Name: [Field name]
- Required: [Yes/No]

QUESTION 2: [If needed]
...
```

Focus on practical, implementable questions that farmers can answer and auditors can verify.
'''
            }
        }
        
        logger.info(f"Question generation data prepared for survey: {survey_name}")
        
        return build_agent_response(event, result)
        
    except Exception as e:
        logger.error(f"Unexpected error: {str(e)}", exc_info=True)
        return build_agent_response(event, {
            'status': 'ERROR',
            'error': f"Unexpected error: {str(e)}"
        })
