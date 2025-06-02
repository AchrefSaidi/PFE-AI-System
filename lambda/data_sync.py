import json
import boto3
import os
import logging
import urllib.parse
from datetime import datetime

logger = logging.getLogger()
logger.setLevel(logging.INFO)

bedrock_agent = boto3.client('bedrock-agent')
s3 = boto3.client('s3')

def json_serial(obj):
    """JSON serializer for objects not serializable by default json encoder"""
    if isinstance(obj, datetime):
        return obj.isoformat()
    raise TypeError(f"Type {type(obj)} not serializable")

def get_metadata_file(bucket, document_key):
    """Get the metadata file for a document"""
    base_name = os.path.splitext(document_key)[0]
    metadata_key = f"{base_name}.metadata.json"
    
    try:
        response = s3.get_object(Bucket=bucket, Key=metadata_key)
        metadata_content = response['Body'].read().decode('utf-8')
        metadata_json = json.loads(metadata_content)
        return metadata_json.get("metadataAttributes", {})
    except Exception as e:
        logger.warning(f"No metadata file found for {document_key}: {str(e)}")
        return {}


def lambda_handler(event, context):
    logger.info("=== SYNC LAMBDA EXECUTION STARTED ===")
    logger.info(f"Received event: {json.dumps(event, default=json_serial)}")
    
    knowledge_base_id = os.environ['KNOWLEDGE_BASE_ID']
    data_source_id    = os.environ['DATA_SOURCE_ID']
    survey_ds_id      = os.environ['SURVEY_DATA_SOURCE_ID']

    logger.info(
        f"Configuration: KnowledgeBase ID: {knowledge_base_id}, "
        f"General DataSource ID: {data_source_id}, Survey DataSource ID: {survey_ds_id}"
    )
    
    results = []

    try:
        # Extract bucket name and object key from the S3 event
        for record in event['Records']:
            bucket = record['s3']['bucket']['name']
            key = urllib.parse.unquote_plus(record['s3']['object']['key'])
            
            if key.endswith('.metadata.json'):
                logger.info(f"Skipping metadata file: {key}")
                continue

            # choose which data source to use based on path
            if key.startswith("documents/survey-ds/"):
                ds_id = survey_ds_id
            else:
                ds_id = data_source_id

            logger.info(f"Processing file: s3://{bucket}/{key} → dataSourceId={ds_id}")
            
            document_metadata = get_metadata_file(bucket, key)

            # Start the data ingestion process
            try:
                ingestion_params = {
                    'knowledgeBaseId': knowledge_base_id,
                    'dataSourceId':    ds_id,
                    'description':     f"Ingestion triggered by Lambda for file: {key}"
                }
                if document_metadata:
                    ingestion_params['documentMetadata'] = document_metadata
                    
                response = bedrock_agent.start_ingestion_job(**ingestion_params)

                logger.info(f"API Response: {json.dumps(response, default=json_serial)}")
                    
                if 'ingestionJob' in response and 'ingestionJobId' in response['ingestionJob']:
                    job_id = response['ingestionJob']['ingestionJobId']
                    logger.info(f"Ingestion job started successfully: Job ID {job_id} for file {key}")
                    results.append({
                        'file': key,
                        'status': 'Started ingestion job',
                        'ingestionJobId': job_id
                        })
                else:
                    logger.error(f"Unexpected response structure: {json.dumps(response, default=json_serial)}")
                    results.append({
                        'file': key,
                        'status': 'Error: Unexpected response structure'
                    })
            except Exception as e:
                logger.error(f"Error starting ingestion job for file {key}: {str(e)}")
                results.append({
                    'file': key,
                    'status': f"Error: {str(e)}"
                })
        logger.info("=== SYNC LAMBDA EXECUTION COMPLETED ===")
        return {
            'statusCode': 200,
            'body': json.dumps(results, default=json_serial)
        }
    
    except Exception as e:
        logger.error(f"Error processing event: {str(e)}")
        logger.info("=== SYNC LAMBDA EXECUTION FAILED ===")

        return {
            'statusCode': 500,
            'body': json.dumps(f"Error processing event: {str(e)}")
        }
