import json
import os
import logging
import boto3

logger = logging.getLogger()
logger.setLevel(logging.INFO)
bedrock_agent = boto3.client('bedrock-agent-runtime')

def handler(event, context):
    """
    Lambda handler that enforces metadata filtering for ACRA knowledge base access
    and returns a response in the format Amazon Bedrock Agents requires.
    """
    logger.info(f"Received event: {json.dumps(event)}")

    message_version = event.get("messageVersion")
    action_group    = event.get("actionGroup")
    api_path        = event.get("apiPath")
    http_method     = event.get("httpMethod")
    session_attrs   = event.get("sessionAttributes", {})
    prompt_attrs    = event.get("promptSessionAttributes", {})

    query = None
    
    #Get from requestBody path
    try:
        properties = event.get("requestBody", {}).get("content", {}).get("application/json", {}).get("properties", [])
        if isinstance(properties, list):
            for prop in properties:
                if prop.get("name") == "text" and "value" in prop:
                    query = prop.get("value")
                    break
    except (AttributeError, TypeError):
        pass
    
    #Fallback to inputText if get from requestBody path fails
    if not query:
        query = event.get("inputText")
    
    if not query:
        logger.error("No query parameter provided")
        return _build_error_response(
            message_version, action_group, api_path, http_method,
            session_attrs, prompt_attrs,
            "Query text is required"
        )

    kb_id = os.environ.get("KNOWLEDGE_BASE_ID")
    if not kb_id:
        logger.error("KNOWLEDGE_BASE_ID not set")
        return _build_error_response(
            message_version, action_group, api_path, http_method,
            session_attrs, prompt_attrs,
            "Knowledge base ID is not configured"
        )

    retrieval_config = {
        "vectorSearchConfiguration": {
            "numberOfResults": 5
        }
    }

    #Call Bedrock retrieve API
    try:
        resp = bedrock_agent.retrieve(
            knowledgeBaseId=kb_id,
            retrievalQuery={"text": query},
            retrievalConfiguration=retrieval_config
        )
    except Exception as e:
        logger.exception(f"Error during Bedrock retrieve call: {str(e)}")
        return _build_error_response(
            message_version, action_group, api_path, http_method,
            session_attrs, prompt_attrs,
            f"Retrieval error: {str(e)}"
        )

    #Only include documents with agent_type=acra
    acra_results = []
    for item in resp.get("retrievalResults", []):
        metadata = item.get("metadata", {})
        if metadata.get("agent_type") == "acra":
            acra_results.append({
                "content": item.get("content", {}).get("text", ""),
                "metadata": metadata,
                "score": item.get("score", 0.0)
            })
    
    logger.info(f"Retrieved {len(resp.get('retrievalResults', []))} total results, filtered to {len(acra_results)} ACRA results")
    
    envelope = {
        "messageVersion": message_version,
        "response": {
            "actionGroup":    action_group,
            "apiPath":        api_path,
            "httpMethod":     http_method,
            "httpStatusCode": 200,
            "responseBody": {
                "application/json": {
                    "body": json.dumps({
                        "results":    acra_results,
                        "queryText":  query,
                        "filteredBy": "agent_type=acra"
                    })
                }
            }
        },
        "sessionAttributes":       session_attrs,
        "promptSessionAttributes": prompt_attrs,
        "knowledgeBasesConfiguration": [
            {
                "knowledgeBaseId":        kb_id,
                "retrievalConfiguration": retrieval_config
            }
        ]
    }

    return envelope

def _build_error_response(version, group, path, method, sess, prompt, message):
    """
    Helper to construct a failure response with HTTP 500.
    """
    return {
        "messageVersion": version,
        "response": {
            "actionGroup":    group,
            "apiPath":        path,
            "httpMethod":     method,
            "httpStatusCode": 500,
            "responseBody": {
                "application/json": {
                    "body": json.dumps({"error": message})
                }
            }
        },
        "sessionAttributes":       sess,
        "promptSessionAttributes": prompt,
        "knowledgeBasesConfiguration": []
    }
