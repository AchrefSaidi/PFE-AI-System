import sys
import os
import json
import logging
import pytest

TEST_DIR = os.path.dirname(__file__)
LAMBDA_DIR = os.path.abspath(os.path.join(TEST_DIR, os.pardir))
sys.path.insert(0, LAMBDA_DIR)

import data_sync
from data_sync import lambda_handler, get_metadata_file, s3, bedrock_agent

class DummyBody:
    def __init__(self, content):
        self._content = content
    def read(self):
        return self._content.encode('utf-8')

def test_get_metadata_file_success(monkeypatch):
    monkeypatch.setattr(
        s3, 'get_object',
        lambda Bucket, Key: {
            'Body': DummyBody(json.dumps({
                'metadataAttributes': {'agent_type': 'acra', 'foo': 'bar'}
            }))
        }
    )
    assert get_metadata_file('my-bucket', 'document.pdf') == {'agent_type': 'acra', 'foo': 'bar'}

def test_get_metadata_file_missing(monkeypatch, caplog):
    monkeypatch.setattr(s3, 'get_object', lambda *args, **kwargs: (_ for _ in ()).throw(Exception("not found")))
    caplog.set_level(logging.WARNING)
    result = get_metadata_file('my-bucket', 'document.pdf')
    assert result == {}
    assert "No metadata file found" in caplog.text

def test_lambda_handler_happy_path(monkeypatch):
    # Ensure all required env vars are present
    monkeypatch.setenv('KNOWLEDGE_BASE_ID',       'kb123')
    monkeypatch.setenv('DATA_SOURCE_ID',          'ds123')
    monkeypatch.setenv('SURVEY_DATA_SOURCE_ID',   'sd123')

    monkeypatch.setattr(data_sync, 'get_metadata_file', lambda b, k: {'agent_type': 'acra'})
    recorded = {}
    class SpyBedrockAgent:
        def start_ingestion_job(self, **kwargs):
            recorded.update(kwargs)
            return {'ingestionJob': {'ingestionJobId': 'job123'}}
    monkeypatch.setattr(data_sync, 'bedrock_agent', SpyBedrockAgent())

    event = {
        'Records': [
            {'s3': {'bucket': {'name': 'bucket'}, 'object': {'key': 'file.pdf'}}}
        ]
    }
    resp = lambda_handler(event, None)

    #HTTP output
    assert resp['statusCode'] == 200
    body = json.loads(resp['body'])
    assert body == [{
        'file': 'file.pdf',
        'status': 'Started ingestion job',
        'ingestionJobId': 'job123'
    }]

    #Input params to Bedrock
    assert recorded == {
        'knowledgeBaseId': 'kb123',
        'dataSourceId':    'ds123',
        'description':     'Ingestion triggered by Lambda for file: file.pdf',
        'documentMetadata': {'agent_type': 'acra'}
    }

def test_lambda_handler_skip_metadata(monkeypatch):
    monkeypatch.setenv('KNOWLEDGE_BASE_ID',       'kb123')
    monkeypatch.setenv('DATA_SOURCE_ID',          'ds123')
    monkeypatch.setenv('SURVEY_DATA_SOURCE_ID',   'sd123')

    event = {
        'Records': [
            {'s3': {'bucket': {'name': 'bucket'}, 'object': {'key': 'file.metadata.json'}}}
        ]
    }
    resp = lambda_handler(event, None)
    assert resp['statusCode'] == 200
    assert json.loads(resp['body']) == []

def test_lambda_handler_bedrock_error(monkeypatch):
    monkeypatch.setenv('KNOWLEDGE_BASE_ID',       'kb123')
    monkeypatch.setenv('DATA_SOURCE_ID',          'ds123')
    monkeypatch.setenv('SURVEY_DATA_SOURCE_ID',   'sd123')
    monkeypatch.setattr(data_sync, 'get_metadata_file', lambda b, k: {})

    class ErrorAgent:
        def start_ingestion_job(self, **kwargs):
            raise Exception("boom")
    monkeypatch.setattr(data_sync, 'bedrock_agent', ErrorAgent())

    event = {
        'Records': [
            {'s3': {'bucket': {'name': 'bucket'}, 'object': {'key': 'file.pdf'}}}
        ]
    }
    resp = lambda_handler(event, None)
    assert resp['statusCode'] == 200
    result = json.loads(resp['body'])[0]
    assert result['status'].startswith('Error')

def test_lambda_handler_bad_event(monkeypatch):
    """A malformed event (no Records) bubbles up to the outer except → 500."""
    monkeypatch.setenv('KNOWLEDGE_BASE_ID',       'kb123')
    monkeypatch.setenv('DATA_SOURCE_ID',          'ds123')
    monkeypatch.setenv('SURVEY_DATA_SOURCE_ID',   'sd123')

    resp = lambda_handler({'foo': 'bar'}, None)
    assert resp['statusCode'] == 500
    assert 'Error processing event' in resp['body']

def test_lambda_handler_survey_prefix(monkeypatch):
    # Ensure files under /documents/survey-ds/ use the survey DS ID
    monkeypatch.setenv('KNOWLEDGE_BASE_ID',       'kb123')
    monkeypatch.setenv('DATA_SOURCE_ID',          'ds123')
    monkeypatch.setenv('SURVEY_DATA_SOURCE_ID',   'sd999')
    monkeypatch.setattr(data_sync, 'get_metadata_file', lambda b, k: {})

    recorded = {}
    class SpyAgent:
        def start_ingestion_job(self, **kwargs):
            recorded.update(kwargs)
            return {'ingestionJob': {'ingestionJobId': 'job999'}}
    monkeypatch.setattr(data_sync, 'bedrock_agent', SpyAgent())

    event = {
        'Records': [
            {'s3': {'bucket': {'name': 'bucket'}, 'object': {'key': 'documents/survey-ds/test.pdf'}}}
        ]
    }
    resp = lambda_handler(event, None)
    assert resp['statusCode'] == 200
    body = json.loads(resp['body'])[0]
    assert body['ingestionJobId'] == 'job999'
    assert recorded['dataSourceId'] == 'sd999'
