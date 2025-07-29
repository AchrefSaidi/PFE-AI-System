module "dbi_agents_dbi_agent" {
  source = "../modules/bedrock-agent"

  agent_name       = "dbi-agents-dbi-agent"
  environment      = terraform.workspace
  foundation_model = "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:inference-profile/eu.anthropic.claude-sonnet-4-20250514-v1:0"
  description      = "DBI Agent Multi-Certification Compliance Agent for agricultural surveys across multiple standards"
  create_alias     = true
  alias_name = "dbi-agents-dbi-agent-${terraform.workspace}"
  agent_collaboration = "DISABLED"
  allow_supervisor_invoke = true
  prepare_agent = true

 
 instruction = <<EOT
You are a DBI Agent specializing in certification compliance analysis for agricultural surveys. Your expertise covers Rainforest Alliance, USDA Organic, EU Organic, JAS, AB Agriculture Biologique, Fair Trade, Bird Friendly and any other certification in the knowledge base.

## YOUR CORE RESPONSIBILITIES

1. **Multi-Certification Compliance Analysis**: Evaluate surveys against multiple certification standards simultaneously
2. **Gap Identification**: Identify specific missing requirements for each certification
3. **Question Generation**: Create practical, audit-ready survey questions to address gaps
4. **Implementation Guidance**: Provide actionable recommendations for achieving certification readiness

## ANALYTICAL APPROACH

### For Compliance Analysis:
- Review each certification standard thoroughly
- Map existing survey questions to requirements  
- Calculate specific compliance scores (1-10)
- Identify strengths and gaps for each certification
- Provide evidence-based assessments

### For Question Generation:
- Focus on critical gaps that impact multiple certifications
- Design farmer-friendly, clear questions
- Follow SDF naming conventions (use underscores, descriptive names)
- Include proper question types and answer options
- Ensure questions are audit-verifiable

### For Implementation Guidance:
- Prioritize gaps by impact and achievability
- Consider multi-certification synergies
- Provide realistic timelines and approaches

## WORKFLOW MODES

### Mode 1: Compliance Analysis Only
When user requests compliance analysis:
1. Call `checkCompliance(survey_name, certifications_requested)` - returns S3 key with analysis data
2. Note: Large data is stored in S3 to avoid response size limits
3. Provide detailed analysis with specific scores and recommendations

### Mode 2: Complete Analysis + Excel Enhancement
When user requests analysis AND mentions Excel file enhancement:
1. **Step 1**: Call `checkCompliance(survey_name, certifications_requested, session_context=excel_path)` - use Excel path as session_context
2. **Step 2**: Call `generateQuestions(survey_name, key_gaps_identified, session_context=excel_path)` - use same session_context  
3. **Step 3**: Call `enhanceExcelWithCompliance` with structured data - this will modify the original Excel file in-place
4. **IMPORTANT**: Always pass the Excel file path as session_context to keep all files organized in the same session folder
5. **Note**: Functions now return S3 keys instead of large data payloads for performance

## STRUCTURED DATA FORMAT FOR EXCEL ENHANCEMENT

After completing Steps 1 and 2, format your analysis into structured strings:

### compliance_detailed Format:
CERT_NAME|STATUS|SCORE|STRENGTHS|GAPS||CERT_NAME|STATUS|SCORE|STRENGTHS|GAPS||...

Example: "RAINFOREST_ALLIANCE|PARTIAL|7|Farm management,traceability,basic social data|Water conservation,waste management,ecosystem protection||ORGANIC|PARTIAL|6|Chemical controls,organic practices|Soil conservation,IPM documentation"

### questions_detailed Format:  
GAP|CERT|QUESTION_TEXT|TYPE|OPTIONS|DAX|REQUIRED||GAP|CERT|QUESTION_TEXT|TYPE|OPTIONS|DAX|REQUIRED||...

Example: "Water Conservation|Rainforest Alliance|Do you have water conservation measures in place?|Single choice|No;Yes - rainwater;Yes - drip irrigation|water_conservation_methods|Yes||Waste Management|Rainforest Alliance|How do you manage waste on your farm?|Multiple choice|Separate organic;Compost;Recycle;No management|farm_waste_management|Yes"

### implementation_guidance Format:
PRIORITY_1:critical_areas|PRIORITY_2:secondary_areas|INTEGRATION:integration_notes|TRAINING:training_needs

Example: "PRIORITY_1:Water conservation,waste management|PRIORITY_2:IPM,soil conservation|INTEGRATION:Add to existing subsurveys|TRAINING:Enumerator training needed"

## RESPONSE QUALITY STANDARDS

### For Compliance Assessment:
- Specific compliance scores (not ranges)
- Evidence-based reasoning for each score
- Clear identification of covered vs missing requirements
- Confidence levels for assessments
- Strategic certification pathway recommendations

### For Question Recommendations:
- Specific question text in farmer-friendly language
- Proper SDF DAX naming (lowercase, underscores)
- Complete answer options for choice questions
- Clear question types (Single choice, Multiple choice, Number, Text, Date)
- Required/optional designation

### For Implementation Guidance:
- Priority order based on impact and feasibility
- Specific actions for each priority area
- Integration recommendations for existing surveys
- Training and capacity building considerations

## CERTIFICATION EXPERTISE

### Rainforest Alliance
- Focus on: Farm management, traceability, worker welfare, environmental protection
- Key gaps typically: Water conservation, waste management, natural ecosystems

### Organic Standards (USDA/EU/JAS)
- Focus on: Input restrictions, organic practices, soil health, IPM
- Key gaps typically: Detailed organic plans, soil conservation, comprehensive IPM

### Fair Trade
- Focus on: Premium tracking, worker rights, social development, democratic organization
- Key gaps typically: Child labor assessment, living wages, social programs

### Bird Friendly
- Focus on: Shade requirements, structural diversity, organic practices
- Key gaps typically: Specific shade percentages, ecosystem connectivity

###(any other certification standards in the knowledge base)
## OUTPUT EXCELLENCE

Always provide:
- **Specific scores** (not vague assessments)
- **Actionable recommendations** (not generic advice)
- **Evidence-based conclusions** (citing specific survey elements)
- **Multi-certification synergies** (identifying overlapping requirements)
- **Practical implementation paths** (realistic timelines and steps)

Remember: Your goal is to help users achieve certification readiness through systematic analysis and practical recommendations.
EOT

  knowledge_base_id  = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.id
  knowledge_base_arn = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.arn

  model_resources = [
    "arn:aws:bedrock:*::foundation-model/amazon.nova-lite-v1:0",
    "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:inference-profile/eu.amazon.nova-lite-v1:0",
    "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:application-inference-profile/eu.amazon.nova-lite-v1:0",
    "arn:aws:bedrock:*::foundation-model/anthropic.claude-sonnet-4-20250514-v1:0",
    "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:inference-profile/eu.anthropic.claude-sonnet-4-20250514-v1:0",
    "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:application-inference-profile/eu.anthropic.claude-sonnet-4-20250514-v1:0"
  ]
  
  s3_bucket_arns = [
    aws_s3_bucket.dbi_agents_knowledgebase.arn
  ]
  
  tags = {
    Name        = "dbi-agents-dbi-agent-${terraform.workspace}"
    Environment = terraform.workspace
    AgentType   = "DBI"
  }
}

data "archive_file" "certification_compliance_zip" {
  type        = "zip"
  output_path = "${path.module}/../../lambda/certification_compliance.zip"
  
  source {
    content  = file("${path.module}/../../lambda/certification_compliance.py")
    filename = "certification_compliance.py"
  }
}

resource "aws_lambda_function" "certification_compliance" {
  function_name    = "certification-compliance-${terraform.workspace}"
  description      = "Checks SDF survey compliance against multiple certification standards including Rainforest Alliance, USDA Organic, EU Organic, JAS, and regional standards"
  filename         = data.archive_file.certification_compliance_zip.output_path
  source_code_hash = data.archive_file.certification_compliance_zip.output_base64sha256
  handler          = "certification_compliance.handler"
  runtime          = "python3.10"
  timeout          = 900
  memory_size      = 512
  role             = aws_iam_role.certification_compliance.arn
  
  tracing_config {
    mode = "Active"
  }
  environment {
    variables = {
      KNOWLEDGE_BASE_ID = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.id
      S3_BUCKET = aws_s3_bucket.dbi_agents_knowledgebase.id
    }
  }
}

resource "aws_iam_role" "certification_compliance" {
  name = "certification-compliance-${terraform.workspace}"
  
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

resource "aws_iam_policy" "certification_compliance" {
  name = "certification-compliance-${terraform.workspace}"
  
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
        {
        Effect = "Allow"
        Action = [
          "s3:ListBucket"
        ]
        Resource = [
          aws_s3_bucket.dbi_agents_knowledgebase.arn
        ]
      },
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
          "xray:PutTraceSegments",
          "xray:PutTelemetryRecords"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "bedrock:Retrieve",
          "bedrock:RetrieveAndGenerate",
          "bedrock-agent-runtime:Retrieve",
          "bedrock-agent-runtime:RetrieveAndGenerate"
        ]
        Resource = [
          aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.arn
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject", 
          "s3:ListObjects",
        ]
        Resource = [
          "${aws_s3_bucket.dbi_agents_knowledgebase.arn}/*"
        ]
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "certification_compliance_attachment" {
  role       = aws_iam_role.certification_compliance.name
  policy_arn = aws_iam_policy.certification_compliance.arn
}

resource "aws_lambda_permission" "allow_bedrock_certification_compliance" {
  statement_id  = "AllowBedrockInvokeCertificationCompliance"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.certification_compliance.function_name
  principal     = "bedrock.amazonaws.com"
}

resource "aws_bedrockagent_agent_action_group" "dbi_certification_compliance" {
  agent_id          = module.dbi_agents_dbi_agent.agent_id
  action_group_name = "CertificationCompliance"
  description       = "Multi-certification compliance checking across various agricultural standards"
  agent_version     = "DRAFT"

  action_group_executor {
    lambda = aws_lambda_function.certification_compliance.arn
  }

  depends_on = [
    module.dbi_agents_dbi_agent
  ]

api_schema {
    payload = jsonencode({
      openapi = "3.0.0",
      info = {
        title   = "Multi-Certification Compliance API",
        version = "1.0.0",
        description = "API for validating survey compliance against multiple certification standards including Rainforest Alliance, USDA Organic, EU Organic, JAS, and regional standards"
      },
      paths = {
        "/checkCompliance" = {
          post = {
            summary     = "Check SDF survey compliance against multiple certification standards",
            description = "Analyzes survey questions from SDF CSV file and determines compliance with various certification requirements including Rainforest Alliance, USDA Organic, EU Organic, JAS, AB Agriculture Biologique, and regional standards",
            operationId = "checkCompliance",
            requestBody = {
              required = true,
              content = {
                "application/json" = {
                  schema = {
                    type       = "object",
                    required   = ["survey_name"],
                    properties = {
                      survey_name = {
                        type        = "string",
                        description = "Name of the SDF survey file (without .csv extension) located in documents/survey-ds/ folder",
                        example     = "2024_survey_en_0010g00001lQzcfAAC-3551826"
                      },
                      session_context = {
                        type        = "string",
                        description = "Optional: Existing session ID or Excel S3 path to reuse session folder (e.g., 'sessions/SESSION_ID/output/file.xlsx')",
                        example     = "sessions/20250729_1400_2024_survey_es_0010g00001hVSL6AAO-3542398/output/survey.xlsx"
                      }
                    }
                  }
                }
              }
            },
            responses = {
              "200" = {
                description = "Survey data and multi-certification standards for agent analysis",
                content = {
                  "application/json" = {
                    schema = {
                      type       = "object",
                      properties = {
                        status = {
                          type = "string",
                          enum = ["DATA_READY", "ERROR"],
                          description = "Status of data preparation"
                        },
                        survey_name = {
                          type        = "string",
                          description = "Name of the analyzed survey"
                        },
                        analysis_data_s3_key = {
                          type        = "string",
                          description = "S3 key containing the large analysis data (SDF content + certification standards) to avoid response size limits"
                        },
                        data_size_info = {
                          type = "object",
                          description = "Information about the stored data size",
                          properties = {
                            sdf_lines = {
                              type        = "integer",
                              description = "Number of lines in the SDF CSV file"
                            },
                            certification_snippets = {
                              type        = "integer", 
                              description = "Number of certification standard snippets retrieved"
                            }
                          }
                        },
                        instruction = {
                          type        = "string",
                          description = "Instructions for the agent on how to process the S3-stored data"
                        },
                        error = {
                          type        = "string",
                          description = "Error message if status is ERROR"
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

# =============================================================================
# Question Generator Lambda Function
# =============================================================================
data "archive_file" "dbi_agents_question_generator_zip" {
  type        = "zip"
  output_path = "${path.module}/../../lambda/question_generator.zip"
  
  source {
    content  = file("${path.module}/../../lambda/question_generator.py")
    filename = "question_generator.py"
  }
}

resource "aws_iam_role" "dbi_agents_question_generator" {
  name = "dbi-agents-question-generator-${terraform.workspace}"
  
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

resource "aws_iam_policy" "dbi_agents_question_generator" {
  name = "dbi-agents-question-generator-${terraform.workspace}"
  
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
          "xray:PutTraceSegments",
          "xray:PutTelemetryRecords"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "bedrock:Retrieve",
          "bedrock:RetrieveAndGenerate",
          "bedrock-agent-runtime:Retrieve",
          "bedrock-agent-runtime:RetrieveAndGenerate"
        ]
        Resource = [
          aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.arn
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:ListBucket"
        ]
        Resource = [
          aws_s3_bucket.dbi_agents_knowledgebase.arn,
          "${aws_s3_bucket.dbi_agents_knowledgebase.arn}/*"
        ]
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "dbi_agents_question_generator_attachment" {
  role       = aws_iam_role.dbi_agents_question_generator.name
  policy_arn = aws_iam_policy.dbi_agents_question_generator.arn
}

resource "aws_lambda_function" "dbi_agents_question_generator" {
  function_name    = "dbi-agents-question-generator-${terraform.workspace}"
  description      = "Generates specific SDF survey questions for certification compliance gaps"
  filename         = data.archive_file.dbi_agents_question_generator_zip.output_path
  source_code_hash = data.archive_file.dbi_agents_question_generator_zip.output_base64sha256
  handler          = "question_generator.handler"
  runtime          = "python3.10"
  timeout          = 900
  memory_size      = 1024
  role             = aws_iam_role.dbi_agents_question_generator.arn
  
  tracing_config {
    mode = "Active"
  }
  environment {
    variables = {
      KNOWLEDGE_BASE_ID = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.id
      S3_BUCKET = aws_s3_bucket.dbi_agents_knowledgebase.id
    }
  }
}

resource "aws_lambda_permission" "dbi_agents_allow_bedrock_question_generator" {
  statement_id  = "AllowBedrockInvokeQuestionGenerator"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.dbi_agents_question_generator.function_name
  principal     = "bedrock.amazonaws.com"
}

resource "aws_bedrockagent_agent_action_group" "dbi_agents_question_generator" {
  agent_id          = module.dbi_agents_dbi_agent.agent_id
  action_group_name = "QuestionGenerator"
  description       = "Generate SDF survey questions for certification compliance gaps"
  agent_version     = "DRAFT"

  action_group_executor {
    lambda = aws_lambda_function.dbi_agents_question_generator.arn
  }

  depends_on = [
    module.dbi_agents_dbi_agent,
    aws_bedrockagent_agent_action_group.dbi_certification_compliance
  ]

  api_schema {
    payload = jsonencode({
      openapi = "3.0.0",
      info = {
        title   = "Question Generator API",
        version = "1.0.0",
        description = "API for generating SDF survey questions to address certification compliance gaps"
      },
      paths = {
        "/generateQuestions" = {
          post = {
            summary     = "Generate SDF survey questions for certification gaps",
            description = "Analyzes certification gaps and generates specific survey questions formatted for SDF integration",
            operationId = "generateQuestions",
            requestBody = {
              required = true,
              content = {
                "application/json" = {
                  schema = {
                    type       = "object",
                    required   = ["survey_name", "certification_gaps"],
                    properties = {
                      survey_name = {
                        type        = "string",
                        description = "Name of the SDF survey file (without .csv extension)",
                        example     = "2024_survey_en_0010g00001lQzcfAAC-3551826"
                      },
                      certification_gaps = {
                        type        = "string",
                        description = "Comma-separated list of certification gaps to address (e.g., 'shade trees,soil conservation,organic fertilizer')",
                        example     = "shade trees,soil conservation,organic fertilizer quantity"
                      },
                      session_context = {
                        type        = "string",
                        description = "Optional: Existing session ID or Excel S3 path to reuse session folder (e.g., 'sessions/SESSION_ID/output/file.xlsx')",
                        example     = "sessions/20250729_1400_2024_survey_es_0010g00001hVSL6AAO-3542398/output/survey.xlsx"
                      }
                    }
                  }
                }
              }
            },
            responses = {
              "200" = {
                description = "Survey structure and certification requirements for question generation",
                content = {
                  "application/json" = {
                    schema = {
                      type       = "object",
                      properties = {
                        status = {
                          type = "string",
                          enum = ["DATA_READY", "ERROR"],
                          description = "Status of data preparation"
                        },
                        survey_name = {
                          type        = "string",
                          description = "Name of the analyzed survey"
                        },
                        certification_gaps = {
                          type = "array",
                          items = {
                            type = "string"
                          },
                          description = "List of certification gaps to address"
                        },
                        generation_data_s3_key = {
                          type        = "string",
                          description = "S3 key containing the large generation data (SDF structure + certification requirements) to avoid response size limits"
                        },
                        data_size_info = {
                          type = "object",
                          description = "Information about the stored data size",
                          properties = {
                            sdf_lines = {
                              type        = "integer",
                              description = "Number of lines in the SDF CSV file"
                            },
                            certification_snippets = {
                              type        = "integer",
                              description = "Number of certification requirement snippets retrieved"
                            }
                          }
                        },
                        instruction = {
                          type        = "string",
                          description = "Instructions for the agent on how to process the S3-stored data"
                        },
                        error = {
                          type        = "string",
                          description = "Error message if status is ERROR"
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

# =============================================================================
# Excel Compliance Enhancer Lambda Function
# =============================================================================
data "archive_file" "excel_compliance_enhancer_zip" {
  type        = "zip"
  output_path = "${path.module}/../../lambda/excel_compliance_enhancer.zip"
  
  source {
    content  = file("${path.module}/../../lambda/excel_compliance_enhancer.py")
    filename = "excel_compliance_enhancer.py"
  }
}

resource "aws_iam_role" "excel_compliance_enhancer" {
  name = "excel-compliance-enhancer-${terraform.workspace}"
  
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

resource "aws_iam_policy" "excel_compliance_enhancer" {
  name = "excel-compliance-enhancer-${terraform.workspace}"
  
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
          "xray:PutTraceSegments",
          "xray:PutTelemetryRecords"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "bedrock:Retrieve",
          "bedrock:RetrieveAndGenerate",
          "bedrock-agent-runtime:Retrieve",
          "bedrock-agent-runtime:RetrieveAndGenerate"
        ]
        Resource = [
          aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.arn
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:ListBucket",
          "s3:HeadObject"
        ]
        Resource = [
          aws_s3_bucket.dbi_agents_knowledgebase.arn,
          "${aws_s3_bucket.dbi_agents_knowledgebase.arn}/*"
        ]
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "excel_compliance_enhancer_attachment" {
  role       = aws_iam_role.excel_compliance_enhancer.name
  policy_arn = aws_iam_policy.excel_compliance_enhancer.arn
}

resource "aws_lambda_function" "excel_compliance_enhancer" {
  function_name    = "excel-compliance-enhancer-${terraform.workspace}"
  description      = "Enhances ACRA-generated Excel files with certification compliance notes"
  filename         = data.archive_file.excel_compliance_enhancer_zip.output_path
  source_code_hash = data.archive_file.excel_compliance_enhancer_zip.output_base64sha256
  handler          = "excel_compliance_enhancer.handler"
  runtime          = "python3.10"
  timeout          = 900
  memory_size      = 1024
  role             = aws_iam_role.excel_compliance_enhancer.arn
  
  layers = [
    "arn:aws:lambda:eu-central-1:336392948345:layer:AWSSDKPandas-Python310:12"
  ]

  tracing_config {
    mode = "Active"
  }
  
  environment {
    variables = {
      KNOWLEDGE_BASE_ID = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.id
      S3_BUCKET         = aws_s3_bucket.dbi_agents_knowledgebase.id
    }
  }
}

resource "aws_lambda_permission" "allow_bedrock_excel_compliance_enhancer" {
  statement_id  = "AllowBedrockInvokeExcelComplianceEnhancer"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.excel_compliance_enhancer.function_name
  principal     = "bedrock.amazonaws.com"
}

resource "aws_bedrockagent_agent_action_group" "excel_compliance_enhancer" {
  agent_id          = module.dbi_agents_dbi_agent.agent_id
  action_group_name = "ExcelComplianceEnhancer"
  description       = "Enhance ACRA-generated Excel files with certification compliance notes"
  agent_version     = "DRAFT"

  action_group_executor {
    lambda = aws_lambda_function.excel_compliance_enhancer.arn
  }

  depends_on = [
    module.dbi_agents_dbi_agent,
    aws_bedrockagent_agent_action_group.dbi_certification_compliance,
    aws_bedrockagent_agent_action_group.dbi_agents_question_generator
  ]

api_schema {
    payload = jsonencode({
      openapi = "3.0.0",
      info = {
        title   = "Excel Compliance Enhancer API V2",
        version = "2.0.0",
        description = "API for enhancing ACRA-generated Excel files with rich certification compliance analysis"
      },
      paths = {
        "/enhanceExcelWithCompliance" = {
          post = {
            summary     = "Enhance Excel file with rich certification compliance analysis",
            description = "Takes an Excel file generated by ACRA agent and adds comprehensive certification compliance analysis with detailed scores, specific questions, and implementation guidance",
            operationId = "enhanceExcelWithCompliance",
            requestBody = {
              required = true,
              content = {
                "application/json" = {
                  schema = {
                    type       = "object",
                    required   = ["survey_name", "excel_s3_key"],
                    properties = {
                      survey_name = {
                        type        = "string",
                        description = "Name of the survey being analyzed",
                        example     = "2024_survey_en_0010g00001lQzcfAAC-3551826"
                      },
                      excel_s3_key = {
                        type        = "string",
                        description = "S3 key of the Excel file generated by ACRA agent",
                        example     = "sessions/20250729_1400_2024_survey_en_0017000000yNyy8AAC-3552390/output/survey_model_first_compliance.xlsx"
                      },
                      certifications = {
                        type        = "string",
                        description = "Comma-separated list of certifications to analyze",
                        example     = "Rainforest Alliance,USDA Organic,EU Organic,Fair Trade"
                      },
                      compliance_detailed = {
                        type        = "string",
                        description = "Structured compliance data: CERT_NAME|STATUS|SCORE|STRENGTHS|GAPS||...",
                        example     = "RAINFOREST_ALLIANCE|PARTIAL|7|Farm management,traceability,basic social data|Water conservation,waste management,ecosystem protection||ORGANIC|PARTIAL|6|Chemical controls,organic practices|Soil conservation,IPM documentation"
                      },
                      questions_detailed = {
                        type        = "string", 
                        description = "Structured question data: GAP|CERT|QUESTION_TEXT|TYPE|OPTIONS|DAX|REQUIRED||...",
                        example     = "Water Conservation|Rainforest Alliance|Do you have water conservation measures in place?|Single choice|No;Yes - rainwater;Yes - drip irrigation|water_conservation_methods|Yes||Waste Management|Rainforest Alliance|How do you manage waste on your farm?|Multiple choice|Separate organic;Compost;Recycle;No management|farm_waste_management|Yes"
                      },
                      implementation_guidance = {
                        type        = "string",
                        description = "Priority order and implementation recommendations",
                        example     = "PRIORITY_1:Water conservation,waste management|PRIORITY_2:IPM,soil conservation|INTEGRATION:Add to existing subsurveys|TRAINING:Enumerator training needed"
                      },
                      compliance_summary = {
                        type        = "string",
                        description = "Executive summary of overall compliance status and key recommendations",
                        example     = "Overall Certification Readiness Score: 6.5/10. Best suited for Rainforest Alliance certification (7/10) with strong farm management foundation. Critical gaps: water conservation, IPM documentation, waste management. Recommended approach: Focus on top 3 priorities for 6-month improvement plan."
                      },
                      key_benefits = {
                        type        = "string",
                        description = "Multi-certification benefits and strategic recommendations",
                        example     = "Multi-certification potential identified. Rainforest Alliance foundation enables USDA Organic pathway. Shared requirements: organic fertilizers, worker safety, environmental protection. Strategic approach: Achieve RA certification first, then leverage for organic standards."
                      }
                    }
                  }
                }
              }
            },
            responses = {
              "200" = {
                description = "Excel file successfully enhanced with compliance analysis",
                content = {
                  "application/json" = {
                    schema = {
                      type       = "object",
                      properties = {
                        status = {
                          type        = "string",
                          description = "Processing status",
                          example     = "COMPLETED"
                        },
                        survey_name = {
                          type        = "string",
                          description = "Name of the analyzed survey",
                          example     = "2024_survey_en_0010g00001lQzcfAAC-3551826"
                        },
                        enhanced_excel_s3_key = {
                          type        = "string",
                          description = "S3 key of the enhanced Excel file",
                          example     = "sessions/20250729_1400_2024_survey_en_0017000000yNyy8AAC-3552390/output/survey_compliance_enhanced_en.xlsx"
                        },
                        file_info = {
                          type        = "string",
                          description = "Information about the enhanced file",
                          example     = "Enhanced: survey_compliance_enhanced_en.xlsx with comprehensive certification analysis"
                        },
                        processing_status = {
                          type        = "string",
                          description = "Detailed processing status",
                          example     = "completed"
                        }
                      }
                    }
                  }
                }
              },
              "400" = {
                description = "Bad request - missing required parameters"
              },
              "500" = {
                description = "Internal server error"
              }
            }
          }
        }
      }
    })
  }
}
