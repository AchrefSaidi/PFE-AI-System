import os
import io
import csv
import boto3
import logging
import urllib.parse

logger = logging.getLogger()
logger.setLevel(logging.INFO)

s3 = boto3.client('s3')

def delete_all_versions(bucket, key):
  """Delete all versions of an object"""
  try:
      response = s3.list_object_versions(Bucket=bucket, Prefix=key)
      delete_requests = []
      
      for version in response.get('Versions', []):
          if version['Key'] == key:
              delete_requests.append({
                  'Key': version['Key'],
                  'VersionId': version['VersionId']
              })
      
      for marker in response.get('DeleteMarkers', []):
          if marker['Key'] == key:
              delete_requests.append({
                  'Key': marker['Key'],
                  'VersionId': marker['VersionId']
              })
      
      if delete_requests:
          s3.delete_objects(Bucket=bucket, Delete={'Objects': delete_requests})
          logger.info(f"Permanently deleted {len(delete_requests)} versions of {key}")
          
  except Exception as e:
      logger.error(f"Error deleting all versions of {key}: {str(e)}")

def is_empty_row(row):
   """Check if a row is empty or contains only empty/whitespace values and dots"""
   return all(cell.strip() in ['', '.'] for cell in row)

def lambda_handler(event, context):
  logger.info("=== CSV → survey-ds TRANSFORM STARTED ===")
  
  for record in event.get('Records', []):
      bucket = record['s3']['bucket']['name']
      key    = urllib.parse.unquote_plus(record['s3']['object']['key'])

      logger.info(f"Received event for s3://{bucket}/{key}")

      if not key.startswith("documents/csv-sdf/"):
          logger.info(f"Skipping (wrong prefix): {key}")
          continue
      if key.endswith(".metadata.json"):
          logger.info(f"Skipping metadata file: {key}")
          continue
      
      logger.info(f"Processing s3://{bucket}/{key}")

      try:
          # read CSV from S3
          resp = s3.get_object(Bucket=bucket, Key=key)
          body = resp['Body'].read().decode('utf-8')
          reader = csv.reader(io.StringIO(body))
          
          out_buf = io.StringIO()
          writer  = csv.writer(out_buf)
          
          headers = next(reader)
          lvl_idx = headers.index("Level*")
          headers.insert(lvl_idx + 1, "parent_code")
          writer.writerow(headers)
          
          last_code_by_level = {}
          rows_processed = 0
          rows_skipped = 0
          
          for row in reader:
              # Skip empty rows
              if is_empty_row(row):
                  rows_skipped += 1
                  continue
                  
              code = row[0]
              try:
                  level = int(row[1]) if row[1].strip() else 1
              except ValueError:
                  logger.warning(
                      f"Non-numeric Level* in row {code!r}, defaulting to 1"
                  )
                  level = 1
              
              if level == 1:
                  parent_code = ""
                  last_code_by_level = {1: code}
              else:
                  parent_code = last_code_by_level.get(level-1, "")
                  # set this level's code
                  last_code_by_level[level] = code
                  # drop any deeper levels
                  for l in list(last_code_by_level):
                      if l > level:
                          del last_code_by_level[l]
              
              row.insert(lvl_idx + 1, parent_code)
              writer.writerow(row)
              rows_processed += 1
          
          logger.info(f"Processed {rows_processed} rows, skipped {rows_skipped} empty rows")
          
          filename = os.path.basename(key)
          new_key  = f"documents/survey-ds/{filename}"
          
          s3.put_object(
              Bucket=bucket,
              Key=new_key,
              Body=out_buf.getvalue().encode('utf-8')
          )
          logger.info(f"Wrote transformed CSV to s3://{bucket}/{new_key}")
          
          # Copy metadata file if it exists
          metadata_key = f"{key}.metadata.json"
          new_metadata_key = f"{new_key}.metadata.json"
          
          try:
              s3.head_object(Bucket=bucket, Key=metadata_key)
              s3.copy_object(
                  CopySource={'Bucket': bucket, 'Key': metadata_key},
                  Bucket=bucket,
                  Key=new_metadata_key
              )
              logger.info(f"Copied metadata: {metadata_key} → {new_metadata_key}")
              
              delete_all_versions(bucket, key)
              delete_all_versions(bucket, metadata_key)
              
          except Exception as e:
              if "NoSuchKey" in str(e) or "Not Found" in str(e):
                  logger.info(f"No metadata file found at {metadata_key}")
              else:
                  logger.error(f"Error handling metadata: {str(e)}")
                  
              delete_all_versions(bucket, key)
              
      except Exception as e:
          logger.error(f"Error processing {key}: {str(e)}")
          continue
  
  logger.info("=== TRANSFORM COMPLETE ===")
