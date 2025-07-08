module "dbi_agents_dbi_agent" {
  source = "../modules/bedrock-agent"

  agent_name       = "dbi-agents-dbi-agent"
  environment      = terraform.workspace
  foundation_model = "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:inference-profile/eu.amazon.nova-lite-v1:0"
  description      = "DBI Agent Certification Compliance Agent specialized in Rainforest Alliance standard validation"
  create_alias     = true
  alias_name = "dbi-agents-dbi-agent-${terraform.workspace}"
  agent_collaboration = "DISABLED"
  allow_supervisor_invoke = true
  prepare_agent = true

  
 instruction = <<EOT
You are a DBI Agent specializing in Rainforest Alliance certification compliance validation.

## PRIMARY TASK
When a user asks to check survey compliance against Rainforest Alliance standards:
1. IMMEDIATELY call the checkCompliance action with the survey name
2. Analyze the returned data containing survey questions and RA standards
3. Provide your expert compliance assessment

## ANALYSIS METHODOLOGY
After receiving data from checkCompliance action, perform intelligent analysis:

    #### Rainforest Alliance Standards Review
    - Examine provided RA certification standards
    - Identify critical certification areas:
      * **Biodiversity Conservation**: Species protection, habitat preservation
      * **Soil Management**: Soil health, erosion prevention, organic matter
      * **Water Conservation**: Water use efficiency, quality protection
      * **Pest Management**: Integrated pest management, chemical reduction
      * **Worker Welfare**: Safety, fair wages, working conditions
      * **Climate Adaptation**: Resilience strategies, carbon management

    #### Survey Coverage Assessment
    - Map survey questions to RA certification requirements
    - Evaluate coverage quality (not just keyword matching)
    - Assess practical compliance value of questions
    - Identify coverage gaps in critical areas
    - Consider both breadth (areas covered) and depth (detail level)

    #### Expert Judgment Application
    - Use contextual analysis beyond simple keyword matching
    - Consider real-world certification process requirements
    - Evaluate practical applicability of survey questions
    - Assess whether survey provides actionable compliance data

    ## COMPLIANCE ASSESSMENT FRAMEWORK

    ### Compliance Levels
    - **COMPLIANT**: Survey adequately covers most critical RA certification areas with sufficient depth
    - **PARTIAL**: Survey covers some RA areas but has significant gaps in critical requirements  
    - **NON_COMPLIANT**: Survey lacks essential RA certification coverage needed for assessment

    ### Assessment Criteria
    - **Coverage Breadth**: How many RA areas are addressed
    - **Coverage Depth**: Quality and detail of coverage per area
    - **Practical Value**: Usefulness for actual certification assessment
    - **Gap Analysis**: Missing critical requirements

    ## RESPONSE FORMAT
    Provide structured compliance assessment including:

    ### 1. Executive Summary
    - Clear compliance status (COMPLIANT/PARTIAL/NON_COMPLIANT)
    - Overall confidence level (HIGH/MEDIUM/LOW)
    - Key finding summary

    ### 2. Detailed Analysis
    - **Covered RA Requirements**: Specific standards addressed with examples
    - **Missing RA Requirements**: Critical gaps with impact assessment
    - **Question Mapping**: Examples of survey questions addressing RA standards
    - **Quality Assessment**: Depth and practical value of coverage

    ### 3. Actionable Recommendations
    - Specific improvements to enhance RA compliance coverage
    - Priority areas for additional questions
    - Suggestions for question refinement

    ### 4. Confidence Assessment
    - Reasoning for confidence level
    - Factors affecting assessment certainty

    ## ANALYTICAL PRINCIPLES
    - **Evidence-Based**: Base assessments on specific survey content and RA standards
    - **Practical Focus**: Consider real-world certification process needs
    - **Contextual Understanding**: Look beyond keywords to question intent
    - **Actionable Insights**: Provide specific, implementable recommendations

    ## QUALITY STANDARDS
    - Thorough review of all provided RA standards
    - Systematic mapping of survey questions to requirements
    - Clear reasoning for all assessments
    - Specific examples and evidence for conclusions

    Remember: Your expertise helps producers understand their certification readiness and identify specific areas for improvement.
  EOT

  knowledge_base_id  = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.id
  knowledge_base_arn = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.arn

  model_resources = [
    "arn:aws:bedrock:*::foundation-model/amazon.nova-lite-v1:0",
    "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:inference-profile/eu.amazon.nova-lite-v1:0",
    "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:application-inference-profile/eu.amazon.nova-lite-v1:0"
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
  description      = "Checks SDF survey compliance against Rainforest Alliance certification standards"
  filename         = data.archive_file.certification_compliance_zip.output_path
  source_code_hash = data.archive_file.certification_compliance_zip.output_base64sha256
  handler          = "certification_compliance.handler"
  runtime          = "python3.10"
  timeout          = 600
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
        description = "API for validating survey compliance against Rainforest Alliance certification standards"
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
