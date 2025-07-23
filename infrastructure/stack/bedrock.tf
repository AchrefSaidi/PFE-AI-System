resource "aws_bedrockagent_knowledge_base" "dbi_agents_knowledge_base" {
  name     = "dbi-agents-knowledge-base-${terraform.workspace}"
  role_arn = aws_iam_role.dbi_agents_bedrock.arn
  knowledge_base_configuration {
    vector_knowledge_base_configuration {
      embedding_model_arn = "arn:aws:bedrock:${var.aws_region}::foundation-model/amazon.titan-embed-text-v2:0"
    }
    type = "VECTOR"
  }
  storage_configuration {
    type = "RDS"
    rds_configuration {
      credentials_secret_arn = aws_secretsmanager_secret.db_credentials.arn
      database_name          = "dbi_agents_default_db"
      table_name             = "knowledge_base_embeddings"
      resource_arn           = aws_rds_cluster.dbi_agents_db.arn
      field_mapping {
        primary_key_field = "id"
        vector_field      = "embedding"
        text_field        = "chunk"
        metadata_field    = "metadata"
      }
    }

  }
  depends_on = [
    aws_rds_cluster.dbi_agents_db,
    aws_rds_cluster_instance.dbi_agents_db_instance,
  ]
}

resource "aws_bedrockagent_data_source" "dbi_agents_data" {
  knowledge_base_id = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.id
  name              = "dbi-agents-data-${terraform.workspace}"

  data_source_configuration {
    type = "S3"
    s3_configuration {
      bucket_arn         = aws_s3_bucket.dbi_agents_knowledgebase.arn
      inclusion_prefixes = ["documents/general-data-source/"]
    }
  }
  data_deletion_policy = "RETAIN"

}

resource "aws_lambda_function" "dbi_agents_data_sync" {
  function_name = "dbi-agents-data-sync-${terraform.workspace}"
  filename    = data.archive_file.lambda_zip.output_path
  handler     = "data_sync.lambda_handler"
  runtime     = "python3.10"
  timeout     = 300
  memory_size = 128
  role        = aws_iam_role.dbi_agents_lambda.arn

  tracing_config {
    mode = "Active"
  }
  
  environment {
    variables = {
      KNOWLEDGE_BASE_ID = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.id
      DATA_SOURCE_ID    = aws_bedrockagent_data_source.dbi_agents_data.data_source_id
      SURVEY_DATA_SOURCE_ID    = aws_bedrockagent_data_source.dbi_agents_survey_data.data_source_id

    }
  }

  depends_on = [
    aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base,
    aws_bedrockagent_data_source.dbi_agents_data
  ]
}

data "archive_file" "lambda_zip" {
  type        = "zip"
  source_file = "${path.module}/../../lambda/data_sync.py"
  output_path = "${path.module}/../../lambda/data_sync.zip"
}

resource "aws_s3_bucket_notification" "dbi_agents_data_notification" {
  bucket = aws_s3_bucket.dbi_agents_knowledgebase.id

  lambda_function {
    lambda_function_arn = aws_lambda_function.dbi_agents_data_sync.arn
    events              = ["s3:ObjectCreated:*"]
    filter_prefix       = "documents/general-data-source/"
  }
  lambda_function {
    lambda_function_arn = aws_lambda_function.dbi_agents_data_sync.arn
    events              = ["s3:ObjectCreated:*"]
    filter_prefix       = "documents/survey-ds/"
  }
  lambda_function {
    lambda_function_arn = aws_lambda_function.dbi_agents_csv_transform.arn
    events              = ["s3:ObjectCreated:*"]
    filter_prefix       = "documents/csv-sdf/"
    filter_suffix       = ".csv"
  }

  depends_on = [
    aws_lambda_function.dbi_agents_data_sync,
    aws_lambda_function.dbi_agents_csv_transform,
    aws_lambda_permission.allow_bucket,
    aws_lambda_permission.dbi_agents_allow_csv_trigger
  ]
}
# --- Second Data Source: CSV with Default Parsing & Hierarchical Chunking ---
resource "aws_bedrockagent_data_source" "dbi_agents_survey_data" {
  name                 = "dbi-agents-survey-data-${terraform.workspace}"
  knowledge_base_id    = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.id
  data_deletion_policy = "RETAIN"

  data_source_configuration {
    type = "S3"
    s3_configuration {
      bucket_arn         = aws_s3_bucket.dbi_agents_knowledgebase.arn
      inclusion_prefixes = ["documents/survey-ds/"]
    }
  }

  vector_ingestion_configuration {
    chunking_configuration {
      chunking_strategy = "HIERARCHICAL"
      hierarchical_chunking_configuration {
        level_configuration {
          max_tokens = 1500
        }
        level_configuration {
          max_tokens = 300
        }
        overlap_tokens = 60
      }
    }
  }

  depends_on = [
    aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base,
  ]
}

data "archive_file" "csv_transform_zip" {
  type        = "zip"
  source_file = "${path.module}/../../lambda/csv_survey_transform.py"
  output_path = "${path.module}/../../lambda/csv_survey_transform.zip"
}

resource "aws_lambda_function" "dbi_agents_csv_transform" {
  function_name = "dbi-agents-csv-transform-${terraform.workspace}"
  description   = "Transform csv file to include parent_code"
  filename      = data.archive_file.csv_transform_zip.output_path
  handler       = "csv_survey_transform.lambda_handler"
  runtime       = "python3.10"
  timeout       = 300
  memory_size   = 128
  role          = aws_iam_role.dbi_agents_lambda.arn
  
  tracing_config {
    mode = "Active"
  }
  
}


resource "aws_lambda_permission" "dbi_agents_allow_csv_trigger" {
  statement_id  = "AllowExecutionFromS3"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.dbi_agents_csv_transform.function_name
  principal     = "s3.amazonaws.com"
  source_arn    = aws_s3_bucket.dbi_agents_knowledgebase.arn

  depends_on = [aws_lambda_function.dbi_agents_csv_transform]
}
