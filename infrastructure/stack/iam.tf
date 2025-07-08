resource "aws_iam_role" "dbi_agents_bedrock" {
  name = "dbi-agents-bedrock-${terraform.workspace}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Principal = {
          Service = "bedrock.amazonaws.com"
        },
        Action = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_policy" "dbi_agents_bedrock" {
  name        = "dbi-agents-bedrock-${terraform.workspace}"
  description = "Policy allowing Bedrock to read from the knowledgebase S3 bucket and write to Aurora RDS."

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Action = ["s3:GetObject", "s3:ListBucket"],
        Resource = [
          aws_s3_bucket.dbi_agents_knowledgebase.arn,
          "${aws_s3_bucket.dbi_agents_knowledgebase.arn}/*"
        ]
      },
      {
        Effect   = "Allow",
        Action   = ["rds:DescribeDBClusters", "rds-data:ExecuteStatement", "rds-data:BatchExecuteStatement", "rds:DeleteDBInstance"],
        Resource = aws_rds_cluster.dbi_agents_db.arn
      },
      {
        Effect   = "Allow",
        Action   = ["secretsmanager:GetSecretValue"],
        Resource = [aws_secretsmanager_secret_version.db_credentials.arn]
      },
      {
        Effect   = "Allow",
        Action   = ["bedrock:InvokeModel"],
        Resource = ["arn:aws:bedrock:eu-central-1::foundation-model/amazon.titan-embed-text-v2:0"]
      },
      {
        Effect   = "Allow",
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"],
        Resource = "arn:aws:logs:*:*:*"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "dbi_agents_bedrock_attachment" {
  role       = aws_iam_role.dbi_agents_bedrock.name
  policy_arn = aws_iam_policy.dbi_agents_bedrock.arn
}

resource "aws_lambda_permission" "allow_bucket" {
  statement_id  = "AllowExecutionFromS3Bucket"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.dbi_agents_data_sync.function_name
  principal     = "s3.amazonaws.com"
  source_arn    = aws_s3_bucket.dbi_agents_knowledgebase.arn
}

resource "aws_iam_role" "dbi_agents_lambda" {
  name = "dbi-agents-lambda-${terraform.workspace}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Principal = {
          Service = "lambda.amazonaws.com"
        },
        Action = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_policy" "dbi_agents_lambda" {
  name        = "dbi-agents-lambda-${terraform.workspace}"
  description = "Policy allowing Lambda to read from S3 and interact with Bedrock Knowledge Base"

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ],
        Resource = "arn:aws:logs:*:*:*"
      },
      {
        Effect = "Allow"
        Action = [
          "xray:PutTraceSegments",
          "xray:PutTelemetryRecords"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow",
        Action = [
          "s3:GetObject",
          "s3:HeadObject",
          "s3:ListBucket",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:DeleteObjectVersion",
          "s3:ListBucketVersions"
        ],
        Resource = [
          aws_s3_bucket.dbi_agents_knowledgebase.arn,
          "${aws_s3_bucket.dbi_agents_knowledgebase.arn}/*"
        ]
      },
      {
        Effect = "Allow",
        Action = [
          "bedrock:StartIngestionJob",
          "bedrock:GetIngestionJob",
          "bedrock:ListIngestionJobs"
        ],
        Resource = [
          aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.arn,
          "${aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.arn}/*",
          "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:data-source/${aws_bedrockagent_data_source.dbi_agents_data.data_source_id}"

        ]
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "dbi_agents_lambda_attachment" {
  role       = aws_iam_role.dbi_agents_lambda.name
  policy_arn = aws_iam_policy.dbi_agents_lambda.arn
}

data "aws_caller_identity" "current" {}
