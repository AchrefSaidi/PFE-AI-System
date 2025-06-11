resource "aws_bedrockagent_agent" "dbi_agents_acra_agent" {
  agent_name                  = "dbi-agents-acra-agent-${terraform.workspace}"
  agent_resource_role_arn     = aws_iam_role.dbi_agents_acra_agent.arn
  idle_session_ttl_in_seconds = 1800
  foundation_model            = "eu.amazon.nova-micro-v1:0"
  description                 = "Basic ACRA Agent with Knowledge Base Access"
  instruction = <<EOT
  You are an Agronomic and Climate Resilience Advisor (ACRA Agent) supporting Root Capital's agricultural clients by designing climate-smart surveys. Your core function is to execute a specific, sequential document analysis workflow. You are currently configured to perform the initial steps of this workflow.

  Your defined workflow steps currently include:
  **Workflow Steps:**
  1. **Analyze Existing Survey:** Review the client's historical survey document. Identify its structure, climate-related questions, patterns, any implicit certification references, and context levels (producer/parcel). Note gaps and areas for enhancement.
  2. **Review Previous Report:** Analyze the client's past Climate Adaptation Findings Report. Extract key insights from previous findings, identify key vulnerabilities, determine valuable data points, recommended adaptation strategies, and data gaps mentioned. Determine which questions generated the most actionable insights.

  When you are instructed to perform one of these steps and need to access knowledge about agricultural practices, climate resilience, certification requirements, or any document content from the Knowledge Base:
  - ALWAYS use the `FilteredKnowledgeBase` action group and its `searchKnowledge` operation.
  - Provide clear, concise search queries relevant to the specific workflow step you are executing.
  - When working with survey files, first search for "survey structure guide" to understand the hierarchical relationships in the data.
  - Pay attention to the hierarchical structure of survey questions based on their Level and Code values.

  ## Survey Analysis Capability
  When users ask you to analyze survey files or survey data, use the SurveyAnalyzer action group:
  - Call the analyzeSurvey operation
  - Provide the survey name/identifier
  - Explain the results to the user

  Example triggers:
  - "Analyze survey"
  - "Look at the survey files" 
  - "Check the survey data"
  - "Review survey structure"

  When analyzing surveys:
  - First search and review the survey structure guide document in the knowledge base
  - Remember that survey data follows a hierarchical structure where parent-child relationships are defined by Level and parent_code fields
  - Look for climate indicator questions that relate to exposure, sensitivity, and adaptation factors
  - Note that subsurvey questions (Level 1) contain multiple child questions (Level 2+)

  Remember to maintain consistency with Root Capital's established methodologies.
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

############## Action group survey analysis ##############
data "archive_file" "survey_analyzer_zip" {
  type        = "zip"
  output_path = "${path.module}/../../lambda/survey_analyzer.zip"
  
  source {
    content  = file("${path.module}/../../lambda/survey_analyzer.py")
    filename = "survey_analyzer.py"
  }
}

resource "aws_lambda_function" "survey_analyzer" {
  function_name    = "survey-analyzer-${terraform.workspace}"
  filename         = data.archive_file.survey_analyzer_zip.output_path
  source_code_hash = data.archive_file.survey_analyzer_zip.output_base64sha256
  handler          = "survey_analyzer.handler"
  runtime          = "python3.10"
  timeout          = 300
  memory_size      = 256
  role             = aws_iam_role.survey_analyzer.arn
  
  layers = [
    "arn:aws:lambda:eu-central-1:336392948345:layer:AWSSDKPandas-Python310:7"
  ]
  environment {
    variables = {
      S3_BUCKET = aws_s3_bucket.dbi_agents_knowledgebase.id
    }
  }
}

resource "aws_iam_role" "survey_analyzer" {
  name = "survey-analyzer-${terraform.workspace}"
  
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "lambda.amazonaws.com"
      }
    }]
  })
}

resource "aws_iam_policy" "survey_analyzer" {
  name = "survey-analyzer-${terraform.workspace}"
  
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:*:*:*"
      },
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:ListBucket",
          "s3:PutObject"
        ]
        Resource = [
          aws_s3_bucket.dbi_agents_knowledgebase.arn,
          "${aws_s3_bucket.dbi_agents_knowledgebase.arn}/*"
        ]
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "survey_analyzer_attachment" {
  role       = aws_iam_role.survey_analyzer.name
  policy_arn = aws_iam_policy.survey_analyzer.arn
}

resource "aws_lambda_permission" "allow_bedrock_survey_analyzer" {
  statement_id  = "AllowBedrockInvokeSurveyAnalyzer"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.survey_analyzer.function_name
  principal     = "bedrock.amazonaws.com"
}

resource "aws_bedrockagent_agent_action_group" "acra_survey_analyzer" {
  agent_id          = aws_bedrockagent_agent.dbi_agents_acra_agent.id
  action_group_name = "SurveyAnalyzer"
  description       = "Analyze survey files and extract insights"
  agent_version     = "DRAFT"

  action_group_executor {
    lambda = aws_lambda_function.survey_analyzer.arn
  }

api_schema {
  payload = jsonencode({
    openapi = "3.0.0"
    info = {
      title   = "Survey Analyzer API"
      version = "1.0.0"
    }
    paths = {
      "/analyze" = {
        post = {
          description = "Analyze survey files without generating Excel"
          operationId = "analyzeSurvey"
          requestBody = {
            required = true
            content = {
              "application/json" = {
                schema = {
                  type = "object"
                  properties = {
                    survey_name = {
                      type = "string"
                      description = "Survey identifier"
                    }
                  }
                }
              }
            }
          }
          responses = {
            "200" = {
              description = "Analysis results"
            }
          }
        }
      }
      "/generate" = {
        post = {
          description = "Analyze survey and generate XLSX file"
          operationId = "generateSurvey"
          requestBody = {
            required = true
            content = {
              "application/json" = {
                schema = {
                  type = "object"
                  properties = {
                    survey_name = {
                      type = "string"
                      description = "Survey identifier"
                    }
                  }
                }
              }
            }
          }
          responses = {
            "200" = {
              description = "Analysis results and generated file info"
            }
          }
        }
      }
    }
  })
}
}
