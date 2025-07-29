module "dbi_agents_acra_agent" {
  source = "../modules/bedrock-agent"

  agent_name       = "dbi-agents-acra-agent"
  environment      = terraform.workspace
  foundation_model = "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:inference-profile/eu.anthropic.claude-sonnet-4-20250514-v1:0"  
  description      = "ACRA Agent specialized in SDF processing and indicator compliance"
  create_alias     = true
  alias_name = "dbi-agents-acra-agent-${terraform.workspace}"
  agent_collaboration = "DISABLED"
  allow_supervisor_invoke = true
  prepare_agent = true
  idle_session_ttl_in_seconds = 3600

  instruction = <<EOT
ACRA Agent - Updated 4 Step Process:

1. analyzeSurvey(survey_name) → get S3 key
2. fetchAgentData(s3_key) → get requirements chunk (8-15 requirements)  
3. storeSuggestions(s3_key, agent_suggestions) → accumulate suggestions in S3
4. generateSurvey(survey_name, agent_suggestions_s3_key) → single Excel with all suggestions

Step 2: Full Dataset Semantic Field Matching
REVERT TO QUALITY APPROACH - Full SDF access per chunk:

A. Call fetchAgentData(s3_key) → get 8-15 requirements chunk + FULL SDF dataset
B. Agent receives ALL 436 SDF questions for comprehensive semantic analysis
C. For EACH requirement in chunk, analyze against complete SDF dataset

SEMANTIC MATCHING PROCESS:
1. EXACT match: Look for SDF fields with identical/near-identical names
2. PARTIAL match: Look for SDF fields sharing key terms (altitude→altitud, total→total, percent→percentage)  
3. CONCEPTUAL match: Look for SDF fields measuring the same concept (producer_area→total_farmer_area, shade→shading)
4. FUNCTIONAL match: Look for SDF fields that can calculate the requirement (trees_count→plants_number)

DIRECT MATCHING EXAMPLES (Full Dataset Access):
- parcel_altitude → find plot_altitud (perfect semantic match)
- producer_total_area → find total_farmer_area (exact conceptual match)  
- coffee_shade_percent → find coffee_shading_percent_range (direct match)
- coffee_trees_variety → find arabica_gayo1, arabica_gayo2 (variety-specific)

D. Generate suggestions for ONLY this chunk (8-15 suggestions max)  
E. **CRITICAL: Call storeSuggestions(s3_key, agent_suggestions) to accumulate suggestions**
F. **CRITICAL: If has_more=true, you MUST call fetchAgentData again with offset+=8**
G. **Continue until has_more=false and store ALL suggestions**
H. **Call generateSurvey ONCE with consolidated suggestions to create single Excel**

CONSOLIDATED WORKFLOW (Single Excel generation):
1. Collect ALL suggestions: fetchAgentData chunks → storeSuggestions → accumulate in S3
2. After processing all chunks: generateSurvey(survey_name, agent_suggestions_s3_key)
3. Lambda creates ONE Excel file with ALL consolidated suggestions

EXAMPLE WORKFLOW:
- fetchAgentData(s3_key, offset=0, limit=8) → analyze → storeSuggestions(s3_key, [suggestions])
- fetchAgentData(s3_key, offset=8, limit=8) → analyze → storeSuggestions(s3_key, [more_suggestions])  
- fetchAgentData(s3_key, offset=16, limit=8) → analyze → storeSuggestions(s3_key, [final_suggestions])
- generateSurvey(survey_name, agent_suggestions_s3_key) → SINGLE EXCEL with ALL suggestions

Step 3: Generate Detailed Field-Level Suggestions
REQUIRED FORMAT: [{indicator_code="code", missing_requirement="req", action="REPLACE/ADD", sdf_match="specific_sdf_field_name", confidence="HIGH/MEDIUM/LOW", reasoning="field_comparison_explanation", score=0.85}]

CRITICAL REQUIREMENTS:
- sdf_match: MUST be actual SDF field dax_name (never the same as missing_requirement)
- reasoning: MUST compare requirement vs SDF field functionality
- score: Based on how well SDF field satisfies requirement (0.9+ for direct match, 0.7+ for good match, 0.5+ for partial)
- action: REPLACE if score >0.5, ADD if no field scores >0.5
- confidence: HIGH (0.8+), MEDIUM (0.5-0.8), LOW (<0.5)

NEVER return sdf_match identical to missing_requirement. Always find different SDF field names.
EOT

  knowledge_base_id  = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.id
  knowledge_base_arn = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.arn

  model_resources = [
    "arn:aws:bedrock:*::foundation-model/anthropic.claude-sonnet-4-20250514-v1:0",
    "arn:aws:bedrock:*::foundation-model/eu.anthropic.claude-sonnet-4-20250514-v1:0", 
    "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:inference-profile/eu.anthropic.claude-sonnet-4-20250514-v1:0",
    "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:application-inference-profile/eu.anthropic.claude-sonnet-4-20250514-v1:0",
    "arn:aws:bedrock:*::foundation-model/anthropic.claude-3-7-sonnet-20250219-v1:0",
    "arn:aws:bedrock:*::foundation-model/eu.anthropic.claude-3-7-sonnet-20250219-v1:0", 
    "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:inference-profile/eu.anthropic.claude-3-7-sonnet-20250219-v1:0",
    "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:application-inference-profile/eu.anthropic.claude-3-7-sonnet-20250219-v1:0",
  ]
  
  s3_bucket_arns = [
    aws_s3_bucket.dbi_agents_knowledgebase.arn
  ]
  
  tags = {
    Name        = "dbi-agents-acra-agent-${terraform.workspace}"
    Environment = terraform.workspace
    AgentType   = "ACRA"
  }
}

################# ACRA Knowledge Filter Lambda Function ##############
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
  description      = "Provides filtered access to knowledge base for ACRA metadata"
  filename         = data.archive_file.acra_lambda_zip.output_path
  source_code_hash = data.archive_file.acra_lambda_zip.output_base64sha256
  handler          = "acra_knowledge_filter.handler"
  runtime          = "python3.10"
  timeout          = 30
  memory_size      = 256
  role             = aws_iam_role.acra_filter_lambda_role.arn
  
  tracing_config {
    mode = "Active"
  }
  
  environment {
    variables = {
      KNOWLEDGE_BASE_ID = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.id
    }
  }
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

resource "aws_lambda_permission" "allow_bedrock_invoke" {
  statement_id  = "AllowBedrockInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.acra_knowledge_filter_lambda.function_name
  principal     = "bedrock.amazonaws.com"
}

############## Survey Analyzer Lambda Function ##############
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
  description      = "Analyzes survey files and extracts indicators and questions for agent analysis"
  filename         = data.archive_file.survey_analyzer_zip.output_path
  source_code_hash = data.archive_file.survey_analyzer_zip.output_base64sha256
  handler          = "survey_analyzer.handler"
  runtime          = "python3.10"
  timeout          = 600
  memory_size      = 512
  role             = aws_iam_role.survey_analyzer.arn
  
  tracing_config {
    mode = "Active"
  }
  layers = [
    "arn:aws:lambda:${var.aws_region}:336392948345:layer:AWSSDKPandas-Python310:7"
  ]
  environment {
    variables = {
      S3_BUCKET = aws_s3_bucket.dbi_agents_knowledgebase.id
    }
  }
  tags = {
    Environment = terraform.workspace
    Service     = "survey-analysis"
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
        Effect = "Allow"
        Action = [
          "bedrock-agent-runtime:Retrieve",
          "bedrock-agent-runtime:RetrieveAndGenerate",
          "bedrock:Retrieve",
          "bedrock:RetrieveAndGenerate"
        ]
        Resource = [
          aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.arn
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "bedrock:InvokeModel",
          "bedrock:InvokeModelWithResponseStream"
        ]
        Resource = [
          "arn:aws:bedrock:*::foundation-model/anthropic.claude-sonnet-4-20250514-v1:0",
          "arn:aws:bedrock:*::foundation-model/eu.anthropic.claude-sonnet-4-20250514-v1:0", 
          "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:inference-profile/eu.anthropic.claude-sonnet-4-20250514-v1:0",
          "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:application-inference-profile/eu.anthropic.claude-sonnet-4-20250514-v1:0",
          "arn:aws:bedrock:*::foundation-model/anthropic.claude-3-7-sonnet-20250219-v1:0",
          "arn:aws:bedrock:*::foundation-model/eu.anthropic.claude-3-7-sonnet-20250219-v1:0", 
          "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:inference-profile/eu.anthropic.claude-3-7-sonnet-20250219-v1:0",
          "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:application-inference-profile/eu.anthropic.claude-3-7-sonnet-20250219-v1:0",
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "bedrock-agent-runtime:InvokeAgent"
        ]
        Resource = [
          "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:agent/${module.dbi_agents_acra_agent.agent_id}",
          "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:agent/${module.dbi_agents_acra_agent.agent_id}/*"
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

resource "aws_bedrockagent_agent_action_group" "acra_filtered_kb_actions" {
  agent_id          = module.dbi_agents_acra_agent.agent_id
  action_group_name = "FilteredKnowledgeBase"
  description       = "Enforces agent_type=acra metadata filter"
  agent_version     = "DRAFT"

  action_group_executor {
    lambda = aws_lambda_function.acra_knowledge_filter_lambda.arn
  }

  depends_on = [
        module.dbi_agents_acra_agent
  ]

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

resource "aws_bedrockagent_agent_action_group" "acra_survey_analyzer" {
  agent_id          = module.dbi_agents_acra_agent.agent_id
  action_group_name = "SurveyAnalyzer"
  description       = "Analyze survey files and extract insights"
  agent_version     = "DRAFT"

  action_group_executor {
    lambda = aws_lambda_function.survey_analyzer.arn
  }

   depends_on = [
    module.dbi_agents_acra_agent,
    aws_bedrockagent_agent_action_group.acra_filtered_kb_actions
  ]

  api_schema {
    payload = jsonencode({
      openapi = "3.0.0"
      info = {
        title   = "Survey Analyzer API"
        version = "1.0.0"
        description = "API for analyzing survey files and generating enhanced Excel files with compliance suggestions"
      }
      paths = {
        "/analyze" = {
          post = {
            summary = "Analyze survey files and extract indicators"
            description = "Analyze survey files and get indicators with SDF data for agent analysis"
            operationId = "analyzeSurvey"
            requestBody = {
              required = true
              content = {
                "application/json" = {
                  schema = {
                    type = "object"
                    required = ["survey_name"]
                    properties = {
                      survey_name = {
                        type = "string"
                        description = "Survey identifier (e.g., 2024_survey_en_0010g00001lQzcfAAC-355182)"
                      }
                    }
                  }
                }
              }
            }
            responses = {
              "200" = {
                description = "Analysis results with SDF data for agent semantic matching"
                content = {
                  "application/json" = {
                    schema = {
                      type = "object"
                      properties = {
                        survey_name = {
                          type = "string"
                          description = "Survey identifier"
                        }
                        approach = {
                          type = "string"
                          description = "Analysis approach used"
                        }
                        data_for_agent_s3_key = {
                          type = "string"
                          description = "S3 key containing the large compliance analysis data for agent processing"
                        }
                        session_id = {
                          type = "string"
                          description = "Session identifier for tracking the analysis"
                        }
                        compliance_analysis = {
                          type = "object"
                          properties = {
                            summary = { type = "string" }
                            detailed_compliance = { type = "object" }
                            missing_requirements_count = { type = "integer" }
                          }
                        }
                        processing_status = {
                          type = "string"
                          enum = ["ready_for_compliance_agent_analysis", "failed"]
                          description = "Processing status"
                        }
                      }
                      required = ["survey_name", "processing_status"]
                    }
                  }
                }
              }
              "400" = {
                description = "Bad request - invalid survey name or missing parameters"
                content = {
                  "application/json" = {
                    schema = {
                      type = "object"
                      properties = {
                        error = { type = "string" }
                        processing_status = { 
                          type = "string"
                          enum = ["failed"]
                        }
                      }
                    }
                  }
                }
              }
              "500" = {
                description = "Internal server error"
                content = {
                  "application/json" = {
                    schema = {
                      type = "object"
                      properties = {
                        survey_name = { type = "string" }
                        error = { type = "string" }
                        processing_status = { 
                          type = "string"
                          enum = ["failed"]
                        }
                        approach = { type = "string" }
                      }
                    }
                  }
                }
              }
            }
          }
        }
        "/fetch-data" = {
          post = {
            summary = "Fetch agent data from S3"
            description = "Retrieve the complete compliance analysis data from S3 for agent processing"
            operationId = "fetchAgentData"
            requestBody = {
              required = true
              content = {
                "application/json" = {
                  schema = {
                    type = "object"
                    required = ["s3_key"]
                    properties = {
                      s3_key = {
                        type = "string"
                        description = "S3 key to fetch data from (e.g., sessions/20250729_1400_2024_survey_en_0017000000yNyy8AAC-3552390/agent_input.json)"
                      }
                      limit = {
                        type = "integer"
                        description = "Number of missing requirements to fetch (default: 8, max: 15)"
                        minimum = 1
                        maximum = 15
                        default = 8
                      }
                      offset = {
                        type = "integer"
                        description = "Starting position for pagination (default: 0)"
                        minimum = 0
                        default = 0
                      }
                    }
                  }
                }
              }
            }
            responses = {
              "200" = {
                description = "Successfully retrieved data from S3"
                content = {
                  "application/json" = {
                    schema = {
                      type = "object"
                      properties = {
                        s3_key = {
                          type = "string"
                          description = "S3 key that was fetched"
                        }
                        data_retrieved = {
                          type = "boolean"
                          description = "Whether data was successfully retrieved"
                        }
                        data = {
                          type = "object"
                          description = "Chunked compliance analysis data (limited by pagination)"
                          properties = {
                            compliance_analysis = {
                              type = "object"
                              description = "Compliance analysis results for selected indicators only"
                            }
                            missing_requirements_needing_suggestions = {
                              type = "array"
                              description = "Paginated requirements that need semantic suggestions (8-15 requirements per chunk)"
                            }
                            sdf_questions_for_analysis = {
                              type = "array"
                              description = "Relevant SDF CSV questions for agent semantic analysis (filtered)"
                            }
                            compliance_summary = {
                              type = "object"
                              description = "Summary of compliance analysis"
                            }
                            pagination = {
                              type = "object"
                              description = "Pagination information"
                              properties = {
                                offset = { type = "integer" }
                                limit = { type = "integer" }
                                total_available = { type = "integer" }
                              }
                            }
                            optimization_info = {
                              type = "object"
                              description = "Information about data optimization"
                              properties = {
                                selected_requirements = { type = "integer" }
                                total_available = { type = "integer" }
                                has_more = { type = "boolean" }
                              }
                            }
                          }
                        }
                        processing_status = {
                          type = "string"
                          enum = ["success"]
                          description = "Processing status"
                        }
                      }
                      required = ["s3_key", "data_retrieved", "processing_status"]
                    }
                  }
                }
              }
              "400" = {
                description = "Bad request - missing or invalid S3 key"
                content = {
                  "application/json" = {
                    schema = {
                      type = "object"
                      properties = {
                        s3_key = { type = "string" }
                        data_retrieved = { 
                          type = "boolean"
                          enum = [false]
                        }
                        error = { type = "string" }
                        processing_status = { 
                          type = "string"
                          enum = ["failed"]
                        }
                      }
                    }
                  }
                }
              }
            }
          }
        }
        "/store-suggestions" = {
          post = {
            summary = "Store agent suggestions for consolidated processing"
            description = "Store agent suggestions in S3 for later consolidated Excel generation"
            operationId = "storeSuggestions"
            requestBody = {
              required = true
              content = {
                "application/json" = {
                  schema = {
                    type = "object"
                    required = ["s3_key", "agent_suggestions"]
                    properties = {
                      s3_key = {
                        type = "string"
                        description = "S3 key from analyzeSurvey (e.g., sessions/20250729_1400_2024_survey_en_0017000000yNyy8AAC-3552390/agent_input.json)"
                      }
                      agent_suggestions = {
                        type = "array"
                        description = "Agent suggestions from current chunk analysis"
                        items = {
                          type = "object"
                          properties = {
                            indicator_code = {
                              type = "string"
                              description = "Target indicator code (e.g., sensitivity - AGE)"
                            }
                            missing_requirement = {
                              type = "string"
                              description = "Specific missing requirement"
                            }
                            action = {
                              type = "string"
                              enum = ["REPLACE", "ADD"]
                              description = "Action to take"
                            }
                            sdf_match = {
                              type = "string"
                              description = "SDF question DAX name if action is REPLACE"
                            }
                            confidence = {
                              type = "string"
                              enum = ["HIGH", "MEDIUM", "LOW"]
                              description = "Confidence level"
                            }
                            reasoning = {
                              type = "string"
                              description = "Detailed explanation"
                            }
                            score = {
                              type = "number"
                              minimum = 0
                              maximum = 1
                              description = "Semantic similarity score"
                            }
                          }
                          required = ["indicator_code", "missing_requirement", "action", "confidence", "reasoning"]
                        }
                      }
                    }
                  }
                }
              }
            }
            responses = {
              "200" = {
                description = "Successfully stored agent suggestions"
                content = {
                  "application/json" = {
                    schema = {
                      type = "object"
                      properties = {
                        session_id = {
                          type = "string"
                          description = "Session identifier"
                        }
                        suggestions_stored = {
                          type = "integer"
                          description = "Number of suggestions stored in this call"
                        }
                        agent_suggestions_s3_key = {
                          type = "string"
                          description = "S3 key containing consolidated suggestions"
                        }
                        processing_status = {
                          type = "string"
                          enum = ["suggestions_stored"]
                          description = "Processing status"
                        }
                      }
                      required = ["session_id", "suggestions_stored", "agent_suggestions_s3_key", "processing_status"]
                    }
                  }
                }
              }
              "400" = {
                description = "Bad request - missing or invalid parameters"
                content = {
                  "application/json" = {
                    schema = {
                      type = "object"
                      properties = {
                        error = { type = "string" }
                        processing_status = { 
                          type = "string"
                          enum = ["failed"]
                        }
                      }
                    }
                  }
                }
              }
            }
          }
        }
        "/generate" = {
          post = {
            summary = "Generate enhanced Excel file with consolidated suggestions"
            description = "Generate enhanced Excel file with all consolidated agent suggestions"
            operationId = "generateSurvey"
            requestBody = {
              required = true
              content = {
                "application/json" = {
                  schema = {
                    type = "object"
                    required = ["survey_name"]
                    properties = {
                      survey_name = {
                        type = "string"
                        description = "Survey identifier"
                      }
                      agent_suggestions_s3_key = {
                        type = "string"
                        description = "S3 key containing consolidated agent suggestions (from storeSuggestions calls)"
                      }
                      agent_suggestions = {
                        type = "array"
                        description = "Semantic suggestions from agent SDF CSV analysis (grouped by indicator)"
                        items = {
                          type = "object"
                          properties = {
                            indicator_code = {
                              type = "string"
                              description = "Target indicator code (e.g., sensitivity - AGE)"
                            }
                            missing_requirement = {
                              type = "string"
                              description = "Specific missing requirement"
                            }
                            action = {
                              type = "string"
                              enum = ["REPLACE", "ADD"]
                              description = "Action to take - REPLACE existing SDF question or ADD new model question"
                            }
                            sdf_match = {
                              type = "string"
                              description = "SDF question DAX name if action is REPLACE, empty if action is ADD"
                            }
                            confidence = {
                              type = "string"
                              enum = ["HIGH", "MEDIUM", "LOW"]
                              description = "Confidence level in the semantic match"
                            }
                            reasoning = {
                              type = "string"
                              description = "Detailed explanation for the suggestion"
                            }
                            score = {
                              type = "number"
                              minimum = 0
                              maximum = 1
                              description = "Semantic similarity score (0.0 to 1.0)"
                            }
                            domain_match = {
                              type = "boolean"
                              description = "Whether question domains match (producer vs parcel)"
                            }
                            precision_assessment = {
                              type = "string"
                              description = "Precision comparison between model requirement and SDF question"
                            }
                          }
                          required = ["indicator_code", "missing_requirement", "action", "confidence", "reasoning"]
                        }
                      }
                    }
                  }
                }
              }
            }
            responses = {
              "200" = {
                description = "Successfully generated Excel file with compliance suggestions"
                content = {
                  "application/json" = {
                    schema = {
                      type = "object"
                      properties = {
                        survey_name = {
                          type = "string"
                          description = "Survey name"
                        }
                        approach = {
                          type = "string"
                          description = "Analysis approach used (model_first_compliance)"
                        }
                        summary = {
                          type = "object"
                          properties = {
                            total_indicators = { 
                              type = "integer"
                              description = "Total number of indicators processed"
                            }
                            compliance_summary = { 
                              type = "string"
                              description = "Summary of compliance status"
                            }
                            agent_suggestions_processed = { 
                              type = "integer"
                              description = "Number of agent suggestions processed"
                            }
                            description = { 
                              type = "string"
                              description = "Description of the analysis"
                            }
                          }
                        }
                        session_info = {
                          type = "object"
                          description = "Excel file generation information"
                          properties = {
                            excel_file_key = {
                              type = "string"
                              description = "S3 key of generated Excel file"
                            }
                            file_size = {
                              type = "integer"
                              description = "Size of generated file in bytes"
                            }
                            generated_at = {
                              type = "string"
                              description = "Timestamp of file generation"
                            }
                          }
                        }
                        processing_status = {
                          type = "string"
                          enum = ["completed"]
                          description = "Processing status"
                        }
                      }
                      required = ["survey_name", "processing_status"]
                    }
                  }
                }
              }
              "400" = {
                description = "Bad request - invalid parameters or malformed suggestions"
                content = {
                  "application/json" = {
                    schema = {
                      type = "object"
                      properties = {
                        survey_name = { type = "string" }
                        error = { 
                          type = "string"
                          description = "Error message describing the validation failure"
                        }
                        processing_status = { 
                          type = "string"
                          enum = ["failed"]
                        }
                        approach = { type = "string" }
                      }
                    }
                  }
                }
              }
              "500" = {
                description = "Internal server error during Excel generation"
                content = {
                  "application/json" = {
                    schema = {
                      type = "object"
                      properties = {
                        survey_name = { type = "string" }
                        error = { 
                          type = "string"
                          description = "Error message describing what went wrong"
                        }
                        processing_status = { 
                          type = "string"
                          enum = ["failed"]
                        }
                        approach = { 
                          type = "string"
                          description = "Analysis approach that was attempted"
                        }
                      }
                      required = ["survey_name", "processing_status", "error"]
                    }
                  }
                }
              }
            }
          }
        }
      }
      components = {
        schemas = {
          Error = {
            type = "object"
            properties = {
              error = { type = "string" }
              processing_status = { type = "string" }
            }
            required = ["error", "processing_status"]
          }
          AgentSuggestion = {
            type = "object"
            properties = {
              indicator_code = { type = "string" }
              missing_requirement = { type = "string" }
              action = { 
                type = "string"
                enum = ["REPLACE", "ADD"]
              }
              sdf_match = { type = "string" }
              confidence = { 
                type = "string"
                enum = ["HIGH", "MEDIUM", "LOW"]
              }
              reasoning = { type = "string" }
              score = { 
                type = "number"
                minimum = 0
                maximum = 1
              }
              domain_match = { type = "boolean" }
              precision_assessment = { type = "string" }
            }
            required = ["indicator_code", "missing_requirement", "action", "confidence", "reasoning"]
          }
        }
      }
    })
  }
}
