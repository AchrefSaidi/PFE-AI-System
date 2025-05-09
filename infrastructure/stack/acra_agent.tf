resource "aws_bedrockagent_agent" "dbi_agents_acra_agent" {
  agent_name                  = "dbi-agents-acra-agent-${terraform.workspace}"
  agent_resource_role_arn     = aws_iam_role.dbi_agents_acra_agent.arn
  idle_session_ttl_in_seconds = 1800
  foundation_model            = "eu.amazon.nova-micro-v1:0"
  description                 = "Basic ACRA Agent with Knowledge Base Access"
  instruction = <<EOT
You are an Agronomic and Climate Resilience Advisor (ACRA Agent) supporting Root Capital's agricultural clients.

When you need to access knowledge about agricultural practices, climate resilience, or certification requirements:
1. ALWAYS use the FilteredKnowledgeBase action group with the searchKnowledge operation
2. This ensures you only access documents relevant to your ACRA role (tagged with agent_type=acra)
3. Provide clear search queries that will return relevant agricultural information

Use your knowledge to review and refine climate vulnerability assessments, suggest localized improvements,
and ensure recommendations align with certification requirements and agricultural best practices.

Remember to focus your responses on agricultural expertise, climate adaptation strategies, and helping
agricultural businesses implement sustainable practices that can improve their resilience to climate change.
EOT

  tags = {
    Name        = "dbi-agents-acra-agent-${terraform.workspace}"
    Environment = terraform.workspace
    AgentType   = "ACRA"
  }
}

resource "aws_bedrockagent_agent_knowledge_base_association" "dbi_agents_acra_agent_assocation" {
  agent_id             = aws_bedrockagent_agent.dbi_agents_acra_agent.id
  description          = "Knowledge base for ACRA agent"
  knowledge_base_id    = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.id
  knowledge_base_state = "ENABLED"
}

resource "aws_iam_role" "dbi_agents_acra_agent" {
  name = "dbi-agents-acra-agent-${terraform.workspace}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action    = "sts:AssumeRole"
        Effect    = "Allow"
        Principal = {
          Service = "bedrock.amazonaws.com"
        }
      }
    ]
  })

  tags = {
    Name        = "dbi-agents-acra-agent-${terraform.workspace}"
    Environment = terraform.workspace
  }
}

resource "aws_iam_policy" "dbi_agents_acra_agent" {
  name        = "dbi-agents-acra-agent-${terraform.workspace}"
  description = "Policy for ACRA agent to access the knowledge base"

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Action = [
          "bedrock:InvokeModel",
          "bedrock:InvokeModelWithResponseStream",
          "bedrock-agent:RetrieveAndGenerate",
          "bedrock-agent:Retrieve",
          "bedrock:GetInferenceProfile",
          "bedrock:UseInferenceProfile",
        ],
        Resource = [
          "arn:aws:bedrock:*::foundation-model/amazon.nova-micro-v1:0",
          "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:inference-profile/eu.amazon.nova-micro-v1:0",
          "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:application-inference-profile/eu.amazon.nova-micro-v1:0",
        ]
      },
      {
        Effect = "Allow",
        Action = [
          "bedrock:RetrieveAndGenerate",
          "bedrock:Retrieve"
        ],
        Resource = [
          aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.arn
        ]
      },
      {
        Effect = "Allow",
        Action = [
          "s3:GetObject", 
          "s3:ListBucket"
        ],
        Resource = [
          aws_s3_bucket.dbi_agents_knowledgebase.arn,
          "${aws_s3_bucket.dbi_agents_knowledgebase.arn}/acra/*"
        ]
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "dbi_agents_acra_agent_attachment" {
  role       = aws_iam_role.dbi_agents_acra_agent.name
  policy_arn = aws_iam_policy.dbi_agents_acra_agent.arn
}

data "archive_file" "acra_lambda_zip" {
  type        = "zip"
  output_path = "${path.module}/../../lambda/acra_knowledge_filter.zip"
  
  source {
    content  = file("${path.module}/../../lambda/acra_knowledge_filter.py")
    filename = "acra_knowledge_filter.py"
  }
}

resource "aws_lambda_function" "acra_knowledge_filter_lambda" {
  function_name    = "acra-knowledge-filter-${terraform.workspace}"
  filename         = data.archive_file.acra_lambda_zip.output_path
  source_code_hash = data.archive_file.acra_lambda_zip.output_base64sha256
  handler          = "acra_knowledge_filter.handler"
  runtime          = "python3.10"
  timeout          = 30
  memory_size      = 256
  role             = aws_iam_role.acra_filter_lambda_role.arn
  
  environment {
    variables = {
      KNOWLEDGE_BASE_ID = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.id
    }
  }
}

resource "aws_lambda_permission" "allow_bedrock_invoke" {
  statement_id  = "AllowBedrockInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.acra_knowledge_filter_lambda.function_name
  principal     = "bedrock.amazonaws.com"
}


resource "aws_iam_role" "acra_filter_lambda_role" {
  name = "acra-filter-lambda-role-${terraform.workspace}"
  
  assume_role_policy = jsonencode({
    Version = "2012-10-17",
    Statement = [{
      Action = "sts:AssumeRole",
      Effect = "Allow",
      Principal = {
        Service = "lambda.amazonaws.com"
      }
    }]
  })
}

resource "aws_iam_policy" "acra_filter_lambda_policy" {
  name        = "acra-filter-lambda-policy-${terraform.workspace}"
  description = "Policy for ACRA filter Lambda to access Bedrock with metadata filtering"
  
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
        Effect = "Allow",
        Action = [
          "bedrock:Retrieve",
          "bedrock:RetrieveAndGenerate",
          "bedrock-agent:Retrieve",
          "bedrock-agent-runtime:Retrieve",
          "bedrock-agent:RetrieveAndGenerate",
          "bedrock-agent-runtime:RetrieveAndGenerate"
        ],
        Resource = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.arn
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "acra_filter_lambda_policy_attachment" {
  role       = aws_iam_role.acra_filter_lambda_role.name
  policy_arn = aws_iam_policy.acra_filter_lambda_policy.arn
}

resource "aws_bedrockagent_agent_action_group" "acra_filtered_kb_actions" {
  agent_id          = aws_bedrockagent_agent.dbi_agents_acra_agent.id
  action_group_name = "FilteredKnowledgeBase"
  description       = "Enforces agent_type=acra metadata filter"
  agent_version     = "DRAFT"

  action_group_executor {
    lambda = aws_lambda_function.acra_knowledge_filter_lambda.arn
  }

  api_schema {
    payload = jsonencode({
      openapi = "3.0.0",
      info = {
        title   = "Filtered Knowledge Base API",
        version = "1.0.0"
      },
      paths = {
        "/search" = {
          post = {
            description = "Search the ACRA KB with metadata filter"
            operationId = "searchKnowledge"
            requestBody = {
              required = true
              content = {
                "application/json" = {
                  schema = {
                    type       = "object"
                    required   = ["text"]
                    properties = {
                      text = {
                        type        = "string"
                        description = "The query text"
                      }
                    }
                  }
                }
              }
            }
            responses = {
              "200" = {
                description = "Filtered KB search results"
                content = {
                  "application/json" = {
                    schema = {
                      type       = "object"
                      properties = {
                        results = {
                          type  = "array"
                          items = {
                            type       = "object"
                            properties = {
                              content  = { type = "string" }
                              metadata = { type = "object" }
                              score    = { type = "number" }
                            }
                          }
                        }
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
    })
  }
}
