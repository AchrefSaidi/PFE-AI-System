resource "aws_bedrockagent_knowledge_base" "dbi_agents_knowledge_base" {
  name     = "dbi-agents-knowledge-base-${terraform.workspace}"
  role_arn = aws_iam_role.dbi_agents_bedrock.arn
  knowledge_base_configuration {
    vector_knowledge_base_configuration {
      embedding_model_arn = "arn:aws:bedrock:eu-central-1::foundation-model/amazon.titan-embed-text-v2:0"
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
      inclusion_prefixes = ["documents/"]
    }
  }
  data_deletion_policy = "RETAIN"

}

resource "aws_lambda_function" "dbi_agents_data_sync" {
  function_name = "dbi-agents-data-sync-${terraform.workspace}"
  filename    = data.archive_file.lambda_zip.output_path
  handler     = "data-sync.lambda_handler"
  runtime     = "python3.10"
  timeout     = 300
  memory_size = 128
  role        = aws_iam_role.dbi_agents_lambda.arn

  environment {
    variables = {
      KNOWLEDGE_BASE_ID = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.id
      DATA_SOURCE_ID    = aws_bedrockagent_data_source.dbi_agents_data.data_source_id
    }
  }

  depends_on = [
    aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base,
    aws_bedrockagent_data_source.dbi_agents_data
  ]
}

data "archive_file" "lambda_zip" {
  type        = "zip"
  source_file = "${path.module}/../../lambda/data-sync.py"
  output_path = "${path.module}/../../lambda/data-sync.zip"
}

resource "aws_s3_bucket_notification" "dbi_agents_data_notification" {
  bucket = aws_s3_bucket.dbi_agents_knowledgebase.id

  lambda_function {
    lambda_function_arn = aws_lambda_function.dbi_agents_data_sync.arn
    events              = ["s3:ObjectCreated:*"]
    filter_prefix       = "documents/"
  }

  depends_on = [
    aws_lambda_function.dbi_agents_data_sync,
    aws_lambda_permission.allow_bucket
  ]
}
