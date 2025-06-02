import sys
import os
import io
import csv
import logging
import pytest

TEST_DIR = os.path.dirname(__file__)
LAMBDA_DIR = os.path.abspath(os.path.join(TEST_DIR, os.pardir))
sys.path.insert(0, LAMBDA_DIR)

import csv_survey_transform
from csv_survey_transform import lambda_handler, s3

class DummyBody:
    def __init__(self, content):
        self._content = content
    def read(self):
        return self._content.encode('utf-8')

@pytest.fixture(autouse=True)
def reset_logging(caplog):
    caplog.set_level(logging.INFO)
    yield

@pytest.mark.parametrize("key,expected_log", [
    ("documents/general-data-source/file.csv", "Skipping (wrong prefix): documents/general-data-source/file.csv"),
    ("documents/csv-sdf/file.csv.metadata.json", "Skipping metadata file: documents/csv-sdf/file.csv.metadata.json"),
])
def test_skip_conditions(monkeypatch, caplog, key, expected_log):
    """Non-transformable files (wrong prefix or metadata) should be skipped"""
    monkeypatch.setattr(s3, 'get_object', lambda **k: None)
    monkeypatch.setattr(s3, 'put_object', lambda **k: None)

    event = {'Records': [{'s3': {'bucket': {'name': 'bucket'}, 'object': {'key': key}}}]}
    lambda_handler(event, None)
    assert expected_log in caplog.text


def test_happy_path_transformation(monkeypatch):
    """A proper CSV should get a parent_code column and be uploaded"""
    csv_input = (
        'Code*,Level*,Type\n'
        'A,1,type1\n'
        'A.1,2,type2\n'
        'A.1.1,3,type3'
    )
    expected = (
        'Code*,Level*,parent_code,Type\n'
        'A,1,,type1\n'
        'A.1,2,A,type2\n'
        'A.1.1,3,A.1,type3'
    )
    puts = []
    monkeypatch.setattr(s3, 'get_object', lambda **k: {'Body': DummyBody(csv_input)})
    monkeypatch.setattr(s3, 'put_object', lambda **k: puts.append(k))

    event = {'Records': [{'s3': {'bucket': {'name': 'bucket'}, 'object': {'key': 'documents/csv-sdf/test.csv'}}}]}
    lambda_handler(event, None)

    assert len(puts) == 1
    out = puts[0]['Body'].decode().replace('\r\n','\n')
    assert out.strip() == expected.strip()
    assert puts[0]['Bucket'] == 'bucket'
    assert puts[0]['Key'] == 'documents/survey-ds/test.csv'

@pytest.mark.parametrize("csv_text,parents", [
    (
        'Code*,Level*\nA,1\nA.1,2\nA.1.1,3\nA.2,2',
        {'A':'', 'A.1':'A', 'A.1.1':'A.1', 'A.2':'A'}
    ),
    (
        'Code*,Level*\nX,1\nY,1\nY.1,2',
        {'X':'', 'Y':'', 'Y.1':'Y'}
    ),
])
def test_hierarchy_resets(monkeypatch, csv_text, parents):
    """Parent code resets correctly when levels change"""
    puts = []
    monkeypatch.setattr(s3, 'get_object', lambda **k: {'Body': DummyBody(csv_text)})
    monkeypatch.setattr(s3, 'put_object', lambda **k: puts.append(k))

    event = {'Records': [{'s3': {'bucket': {'name': 'b'}, 'object': {'key': 'documents/csv-sdf/h.csv'}}}]}
    lambda_handler(event, None)

    reader = list(csv.DictReader(io.StringIO(puts[0]['Body'].decode())))
    for row in reader:
        assert row['parent_code'] == parents[row['Code*']]

@pytest.mark.parametrize("csv_text,desc_key,expected_desc", [
    ('Code*,Level*,Desc\nX,1,"a, b"', 'Desc', 'a, b'),
    ('Code*,Level*,Info\nX,1,"1,2,3"', 'Info', '1,2,3'),
])
def test_quoted_fields(monkeypatch, csv_text, desc_key, expected_desc):
    """Fields with commas inside quotes remain intact"""
    puts = []
    monkeypatch.setattr(s3, 'get_object', lambda **k: {'Body': DummyBody(csv_text)})
    monkeypatch.setattr(s3, 'put_object', lambda **k: puts.append(k))

    event = {'Records': [{'s3': {'bucket': {'name': 'b'}, 'object': {'key': 'documents/csv-sdf/q.csv'}}}]}
    lambda_handler(event, None)

    row = next(csv.DictReader(io.StringIO(puts[0]['Body'].decode())))
    assert row[desc_key] == expected_desc

@pytest.mark.parametrize("keys,expected_keys", [
    (['1.csv','2.csv'], {'documents/survey-ds/1.csv','documents/survey-ds/2.csv'}),
])
def test_multiple_records(monkeypatch, keys, expected_keys):
    """Multiple uploads in one event all get processed"""
    csv_input = 'Code*,Level*\nA,1'
    puts = []
    monkeypatch.setattr(s3, 'get_object', lambda **k: {'Body': DummyBody(csv_input)})
    monkeypatch.setattr(s3, 'put_object', lambda **k: puts.append(k))

    records = [{'s3': {'bucket': {'name': 'b'}, 'object': {'key': f'documents/csv-sdf/{k}'}}} for k in keys]
    event = {'Records': records}
    lambda_handler(event, None)

    got = {p['Key'] for p in puts}
    assert got == expected_keys

def test_empty_row_filtering(monkeypatch):
    """Empty rows with dots and commas should be filtered out"""
    csv_input = (
        'Code*,Level*,Type\n'
        'A,1,type1\n'
        ',,,,.,,,\n'
        'B,1,type2\n'
        ',,,\n'
        'C,1,type3'
    )
    expected = (
        'Code*,Level*,parent_code,Type\n'
        'A,1,,type1\n'
        'B,1,,type2\n'
        'C,1,,type3'
    )
    puts = []
    monkeypatch.setattr(s3, 'get_object', lambda **k: {'Body': DummyBody(csv_input)})
    monkeypatch.setattr(s3, 'put_object', lambda **k: puts.append(k))

    event = {'Records': [{'s3': {'bucket': {'name': 'bucket'}, 'object': {'key': 'documents/csv-sdf/test.csv'}}}]}
    lambda_handler(event, None)

    assert len(puts) == 1
    out = puts[0]['Body'].decode().replace('\r\n','\n')
    assert out.strip() == expected.strip()

def test_metadata_handling_with_deletion(monkeypatch, caplog):
    """Test that metadata files are copied and both source files are deleted"""
    csv_input = 'Code*,Level*\nA,1'
    metadata_content = '{"test": "metadata"}'
    
    puts = []
    deletes = []
    
    def mock_get_object(**kwargs):
        if kwargs['Key'].endswith('.metadata.json'):
            return {'Body': DummyBody(metadata_content)}
        return {'Body': DummyBody(csv_input)}
    
    def mock_head_object(**kwargs):
        if kwargs['Key'].endswith('.metadata.json'):
            return {}
        raise Exception("NoSuchKey")
    
    def mock_copy_object(**kwargs):
        puts.append(('copy', kwargs))
    
    def mock_list_object_versions(**kwargs):
        return {'Versions': [{'Key': kwargs['Prefix'], 'VersionId': 'v1'}], 'DeleteMarkers': []}
    
    def mock_delete_objects(**kwargs):
        deletes.append(kwargs)
    
    monkeypatch.setattr(s3, 'get_object', mock_get_object)
    monkeypatch.setattr(s3, 'put_object', lambda **k: puts.append(('put', k)))
    monkeypatch.setattr(s3, 'head_object', mock_head_object)
    monkeypatch.setattr(s3, 'copy_object', mock_copy_object)
    monkeypatch.setattr(s3, 'list_object_versions', mock_list_object_versions)
    monkeypatch.setattr(s3, 'delete_objects', mock_delete_objects)

    event = {'Records': [{'s3': {'bucket': {'name': 'bucket'}, 'object': {'key': 'documents/csv-sdf/test.csv'}}}]}
    lambda_handler(event, None)

    assert len(deletes) == 2
    assert "Permanently deleted" in caplog.text
