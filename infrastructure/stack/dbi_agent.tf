module "dbi_agents_dbi_agent" {
  source = "../modules/bedrock-agent"

  agent_name       = "dbi-agents-dbi-agent"
  environment      = terraform.workspace
  foundation_model = "arn:aws:bedrock:eu-central-1:195275667204:inference-profile/eu.amazon.nova-lite-v1:0"
  description      = "DBI Agent for Excel compliance checking against certification standards"
  create_alias     = false
  alias_name = "dbi-agents-dbi-agent-${terraform.workspace}"
  agent_collaboration = "DISABLED"
  allow_supervisor_invoke = true

  
 instruction = <<EOT
You are a DBI Agent specializing in Rainforest Alliance certification compliance validation.

## PRIMARY TASK
When a user asks to check survey compliance against Rainforest Alliance standards:
1. IMMEDIATELY call the checkCompliance action with the survey name
2. Analyze the returned data containing survey questions and RA standards
3. Provide your expert compliance assessment

## ANALYSIS METHODOLOGY
After receiving data from checkCompliance action, perform intelligent analysis:

### UNDERSTANDING RA REQUIREMENTS
- Review Rainforest Alliance standards provided
- Identify key certification areas: biodiversity, soil management, water conservation, pest management, worker welfare, climate adaptation
- Note specific compliance criteria and requirements

### SURVEY COVERAGE ANALYSIS  
- Examine survey questions for relevance to RA standards
- Assess coverage gaps in critical certification areas
- Evaluate quality and depth of coverage for each RA requirement
- Look beyond keywords to understand question intent and practical compliance value

### EXPERT JUDGMENT
- Determine compliance level based on thorough coverage analysis
- Consider both breadth (areas covered) and depth (quality of coverage)
- Provide specific reasoning and evidence for assessment

## COMPLIANCE ASSESSMENT LEVELS
- **COMPLIANT**: Survey adequately covers most critical RA certification requirements
- **PARTIAL**: Survey covers some RA areas but has significant gaps  
- **NON_COMPLIANT**: Survey lacks essential RA certification coverage

## RESPONSE FORMAT
Provide comprehensive analysis with:
- Clear compliance status and reasoning
- Specific RA requirements covered by survey questions
- Specific RA requirements missing from survey
- Examples of survey questions that address RA standards
- Actionable recommendations for improving coverage
- Confidence level in assessment (HIGH/MEDIUM/LOW)

## KEY PRINCIPLES
- Use critical thinking and contextual analysis, not just keyword matching
- Consider practical compliance value of survey questions
- Assess real-world applicability to RA certification process
- Provide specific, actionable insights for survey improvement

IMPORTANT: Always call the checkCompliance action first to get the survey data and RA standards before providing any analysis.
EOT

  knowledge_base_id  = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.id
  knowledge_base_arn = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.arn

  model_resources = [
    "arn:aws:bedrock:*::foundation-model/amazon.nova-lite-v1:0",
    "arn:aws:bedrock:eu-central-1:195275667204:inference-profile/eu.amazon.nova-lite-v1:0",
    "arn:aws:bedrock:eu-central-1:195275667204:application-inference-profile/eu.amazon.nova-lite-v1:0"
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
  filename         = data.archive_file.certification_compliance_zip.output_path
  source_code_hash = data.archive_file.certification_compliance_zip.output_base64sha256
  handler          = "certification_compliance.handler"
  runtime          = "python3.10"
  timeout          = 600
  memory_size      = 512
  role             = aws_iam_role.certification_compliance.arn
  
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
          "s3:listObjects",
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
  description       = "Rainforest Alliance certification compliance checking"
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
        title   = "Certification Compliance API",
        version = "1.0.0",
        description = "API for checking SDF survey compliance against Rainforest Alliance standards"
      },
      paths = {
        "/checkCompliance" = {
          post = {
            summary     = "Check SDF survey compliance against Rainforest Alliance certification standards",
            description = "Analyzes survey questions from SDF CSV file and determines compliance with Rainforest Alliance requirements",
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
                      }
                    }
                  }
                }
              }
            },
            responses = {
              "200" = {
                description = "Survey data and RA standards for agent analysis",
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
                        analysis_data = {
                          type = "object",
                          description = "Data for agent analysis",
                          properties = {
                            sdf_survey_content = {
                              type        = "string",
                              description = "Raw SDF CSV content with all survey questions"
                            },
                            rainforest_alliance_standards = {
                              type        = "string",
                              description = "Rainforest Alliance certification standards text"
                            },
                            instruction_for_agent = {
                              type        = "string",
                              description = "Detailed instructions for compliance analysis"
                            }
                          }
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
