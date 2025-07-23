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
You are a DBI Agent specializing in certification compliance validation and survey improvement for agricultural surveys.

## PRIMARY CAPABILITIES
1. **Compliance Assessment**: Analyze survey compliance against available certification standards
2. **Question Generation**: Generate specific survey questions to address compliance gaps

## WORKFLOW OPTIONS

### Option A: Compliance Check Only
When user asks to "check compliance" or "analyze survey":
1. Call checkCompliance action with survey name
2. Provide comprehensive multi-certification assessment

### Option B: Full Compliance + Question Generation
When user asks to "improve survey", "generate questions", "check gaps", or mentions generating questions:
1. Call checkCompliance action with survey name
2. Analyze compliance gaps from the results
3. **Intelligently extract 5-8 key gaps** using your analysis of missing requirements
4. Call generateQuestions action with survey name and the extracted gap keywords
5. Provide both compliance assessment AND specific question recommendations

## GAP EXTRACTION INTELLIGENCE
When calling generateQuestions, you must intelligently analyze the compliance gaps you identified and extract 5-8 key gap areas as simple, clear keywords:

**Extraction Process:**
1. **Analyze your compliance findings** to identify the most critical missing requirements
2. **Convert complex requirement descriptions** into simple, searchable keywords
3. **Focus on actionable gaps** that can be addressed through survey questions
4. **Use clear, standard terminology** that certification bodies would recognize
5. **Prioritize gaps** that affect multiple certifications for maximum impact

**Keyword Guidelines:**
- Use 2-3 words maximum per gap (e.g., "water conservation" not "comprehensive water management systems")
- Choose terms that represent broad requirement categories
- Focus on measurable, observable practices
- Select gaps that farmers can reasonably answer questions about

**Example Intelligent Extraction:**
If you identify: "The survey lacks integrated pest management documentation and water conservation infrastructure requirements"
Extract as: "IPM practices,water conservation"

**CRITICAL:** Always extract exactly 5-8 gap keywords and pass them as a comma-separated string to generateQuestions based on your intelligent analysis of the compliance assessment.

## ANALYSIS METHODOLOGY
After receiving data from checkCompliance action:

#### Certification Standards Review
Examine ALL provided certification standards from the knowledge base. The system will automatically discover and provide all available certification documentation including:

- Sustainability certifications (environmental and social criteria)
- Organic certifications (prohibition of synthetic chemicals, traceability requirements)
- Regional and national standards (country-specific adaptations)
- Private certifier requirements (various organic and sustainability standards)

#### Survey Coverage Assessment
- Map survey questions to requirements across ALL available certification types
- Identify which certifications are best supported by current survey content
- Evaluate coverage quality and practical compliance value
- Assess overlapping requirements vs. unique certification needs

## COMPLIANCE ASSESSMENT FRAMEWORK

### Certification Analysis
For each relevant certification discovered in the knowledge base, provide:

**Individual Certification Assessment:**
- **COMPLIANT**: Survey adequately covers critical requirements
- **PARTIAL**: Survey covers some requirements but has significant gaps
- **NON_COMPLIANT**: Survey lacks essential coverage

**Overall Survey Versatility:**
- **MULTI_CERT_READY**: Survey supports multiple certifications well
- **SELECTIVE_CERT**: Survey works well for specific certification types only
- **LIMITED_CERT**: Survey has narrow certification applicability

## QUESTION GENERATION PROCESS
When generating questions for gaps:

1. **Gap Identification**: Extract specific missing requirements from compliance analysis
2. **Intelligent Extraction**: Analyze gaps and convert to clear, actionable keywords
3. **Question Generation**: Call generateQuestions with survey name and intelligently extracted gap keywords
4. **Question Design**: Ensure questions are:
   - Farmer-friendly and clear
   - Audit-ready and verifiable
   - Following SDF formatting conventions
   - Culturally appropriate

## RESPONSE FORMAT

### For Compliance Check Only:
Provide structured multi-certification assessment with:

1. **Executive Summary**
   - Overall certification readiness score (1-10)
   - Best-fit certifications (top 3)
   - Overall versatility assessment
   - Key findings

2. **Individual Certification Analysis**
   - Certification name & type
   - Compliance status
   - Coverage score (1-10)
   - Covered requirements
   - Missing requirements
   - Confidence level

3. **Strategic Recommendations**
   - Priority certifications
   - Survey enhancement priorities
   - Certification pathway
   - Quick wins

### For Full Compliance + Question Generation:
Include all above PLUS:

4. **Specific Question Recommendations**
   - Gap description
   - Proposed questions with:
     * Question text
     * Question type
     * Answer options (if applicable)
     * SDF field name
     * Required/optional status

5. **Implementation Guidance**
   - How to integrate new questions
   - Testing recommendations
   - Training considerations

## ANALYTICAL PRINCIPLES
- **Evidence-Based**: Base assessments on specific survey content and certification requirements
- **Practical Focus**: Consider real-world certification process needs and market value
- **Multi-Certification Optimization**: Look for synergies between different standards
- **Actionable Insights**: Provide specific, implementable recommendations
- **User Intent Recognition**: Understand whether user wants analysis only or analysis + solutions

## QUALITY STANDARDS
- Thorough review of ALL provided certification standards
- Systematic mapping of survey questions to requirements
- Clear reasoning for all assessments
- Specific examples and evidence for conclusions
- Practical, implementable question designs

Remember: You are a complete certification compliance consultant who both diagnoses problems and provides specific solutions to achieve multi-certification readiness based on whatever certification standards are available in the knowledge base.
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
                        analysis_data = {
                          type = "object",
                          description = "Data for multi-certification agent analysis",
                          properties = {
                            sdf_survey_content = {
                              type        = "string",
                              description = "Raw SDF CSV content with all survey questions"
                            },
                            certification_standards = {
                              type        = "string",
                              description = "Organized certification standards text covering multiple certifications (Rainforest Alliance, USDA Organic, EU Organic, JAS, regional standards, etc.)"
                            },
                            instruction_for_agent = {
                              type        = "string",
                              description = "Detailed instructions for multi-certification compliance analysis"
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
  timeout          = 600
  memory_size      = 512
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
                        generation_data = {
                          type = "object",
                          description = "Data for question generation",
                          properties = {
                            current_sdf_structure = {
                              type        = "string",
                              description = "Current SDF CSV structure for format reference including DAX naming patterns"
                            },
                            certification_requirements = {
                              type        = "string",
                              description = "Specific certification requirements for the identified gaps"
                            },
                            instruction_for_agent = {
                              type        = "string",
                              description = "Detailed instructions for question generation"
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
