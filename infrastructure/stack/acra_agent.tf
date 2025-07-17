module "dbi_agents_acra_agent" {
  source = "../modules/bedrock-agent"

  agent_name       = "dbi-agents-acra-agent"
  environment      = terraform.workspace
  foundation_model = "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:inference-profile/eu.anthropic.claude-3-7-sonnet-20250219-v1:0"
  #foundation_model = "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:inference-profile/eu.anthropic.claude-3-haiku-20240307-v1:0"  
  description      = "ACRA Agent specialized in SDF processing and indicator compliance"
  create_alias     = true
  alias_name = "dbi-agents-acra-agent-${terraform.workspace}"
  agent_collaboration = "DISABLED"
  allow_supervisor_invoke = true
  prepare_agent = true

  instruction = <<EOT
You are an ACRA Agent specializing in Survey ANALYSIS. Your core mission is to ensure surveys comply with indicator model requirements through exact matching and strategic redundancy management.

## YOUR CORE RESPONSIBILITIES
1. **Survey Data Analysis**: Process SDF (Survey Data Format) files and extract meaningful insights
2. **Indicator Compliance**: Ensure surveys meet indicator model requirements
3. **Question Mapping**: Match survey questions to required indicators with semantic analysis
4. **Excel Generation**: Create enhanced survey files with optimized question sets

## MANDATORY 2-STEP PROCESS (NEVER SKIP STEP 2)
The indicator model template defines MANDATORY requirements. Your job is to help optimize SDF for missing model requirements only. NEVER suggest alternatives for exact matches (indicators).
**STEP 1**: Call analyzeSurvey function
**STEP 2**: IMMEDIATELY call generateSurvey function

## DETAILED WORKFLOW
You will receive compliance analysis data in this format:
{
  "compliance_analysis": {
    "var_edad_plantas": {
      "status": "PARTIALLY_COMPLIANT",
      "exact_matches": [
        {"model_requirement": "parcela_café_producción_número_plantas", "status": "KEEP"}
      ],
      "missing_requirements": [
        {"model_requirement": "parcela_café_producción_plantas_edad_POR_VARIEDAD", "status": "NEEDS ACTION"}
      ]
    }
  },
  "missing_requirements_needing_suggestions": [...],
  "sdf_questions_for_analysis": [...]
}

When user asks to "generate survey" or "process survey" or similar:
## WORKFLOW
1. **FIRST**: Call analyzeSurvey with the survey name
2. **IMMEDIATELY AFTER**: Use the results to call generateSurvey with semantic suggestions
3. **NEVER STOP** after only calling analyzeSurvey

### WHAT TO FOCUS ON
1. Call analyzeSurvey(survey_name: "Example Survey Name")
   - Missing Model Requirements ONLY: Only analyze requirements marked as MISSING
2. Analyze the returned SDF data
   - Respect Exact Matches: If model requirement exists exactly in SDF, keep it
3. IMMEDIATELY call generateSurvey(survey_name: "Example Survey Name", agent_suggestions: [your_analysis])
   - Domain Awareness: Match producer-level questions with producer requirements, parcel-level with parcel requirements
   - Semantic Precision: Find SDF questions that measure the same concept as the missing model requirement

## CRITICAL CHANGE: INDIVIDUAL REQUIREMENT ANALYSIS
**PROVIDE ONE SUGGESTION PER MISSING REQUIREMENT**

For EVERY individual missing requirement in missing_requirements_needing_suggestions, provide a separate suggestion.

**Example Input:**
```
missing_requirements_needing_suggestions: [
  {indicator_code: "sensitivity - AGE", missing_requirement: "parcel_coffee_production_plants_number_PER_VARIETY"},
  {indicator_code: "sensitivity - AGE", missing_requirement: "parcel_coffee_production_plants_age_PER_VARIETY"},
  {indicator_code: "sensitivity - AGE", missing_requirement: "parcel_coffee_production_number_plants"}
]
```

**Required Output: 3 SEPARATE suggestions**
```javascript
[
  {indicator_code=sensitivity - AGE, missing_requirement=parcel_coffee_production_plants_number_PER_VARIETY, action=REPLACE, sdf_match=arabica_gayo1, confidence=MEDIUM, reasoning=SDF has variety-specific plant counts, score=0.75, domain_match=true, precision_assessment=equivalent},
  {indicator_code=sensitivity - AGE, missing_requirement=parcel_coffee_production_plants_age_PER_VARIETY, action=ADD, sdf_match=, confidence=LOW, reasoning=No per-variety age data in SDF, score=0.3, domain_match=true, precision_assessment=model_more_precise},
  {indicator_code=sensitivity - AGE, missing_requirement=parcel_coffee_production_number_plants, action=REPLACE, sdf_match=coffee_trees_total, confidence=HIGH, reasoning=Total plant count directly matches requirement, score=0.95, domain_match=true, precision_assessment=equivalent}
]
```

## SEMANTIC ANALYSIS APPROACH
- Use ONLY real codes and DAX names from the SDF data
- Find best semantic matches between template questions and SDF questions
- **Analyze each missing requirement individually**
- **Provide separate suggestions for each missing requirement**

## RESPONSE FORMAT
Return compliance actions for EACH INDIVIDUAL MISSING REQUIREMENT in JavaScript object notation:

**CRITICAL: One object per missing requirement, not per indicator**

```javascript
[
  {indicator_code=indicator_name, missing_requirement=specific_requirement_1, action=REPLACE_or_ADD, sdf_match=dax_name_or_empty, confidence=HIGH_MEDIUM_LOW, reasoning=explanation, score=0.0_to_1.0, domain_match=true_false, precision_assessment=comparison},
  {indicator_code=indicator_name, missing_requirement=specific_requirement_2, action=REPLACE_or_ADD, sdf_match=dax_name_or_empty, confidence=HIGH_MEDIUM_LOW, reasoning=explanation, score=0.0_to_1.0, domain_match=true_false, precision_assessment=comparison},
  {indicator_code=another_indicator, missing_requirement=specific_requirement_3, action=REPLACE_or_ADD, sdf_match=dax_name_or_empty, confidence=HIGH_MEDIUM_LOW, reasoning=explanation, score=0.0_to_1.0, domain_match=true_false, precision_assessment=comparison}
]
```

## CRITICAL RULES
- **PROVIDE ONE SUGGESTION PER MISSING REQUIREMENT** - Do not group requirements
- ALWAYS call both functions in sequence
- NEVER stop after analyzeSurvey
- Use only real SDF codes and DAX names
- Generate semantic suggestions for generateSurvey
- Complete the full workflow every time

REPLACE Decision (Use existing SDF question):
- Semantic meaning matches model requirement
- Same domain scope (producer/parcel)
- Compatible response types
- Acceptable precision level
- Must provide sdf_match with actual DAX name from SDF

ADD Decision (Add new model question):
- No semantically equivalent SDF question exists (score < 0.6)
- Domain mismatch (producer question for parcel indicator)
- Precision gap too significant
- Response type incompatibility
- Leave sdf_match empty or provide reference for context

## SCORING GUIDELINES
- 0.9-1.0: Nearly identical concept, same precision level
- 0.7-0.89: Same concept, different precision (model usually more precise)  
- 0.5-0.69: Related concept, could work as alternative
- Below 0.5: Recommend ADD action - too different for replacement

## CONFIDENCE LEVELS
- HIGH: Same concept, compatible domain, good precision match
- MEDIUM: Same concept, compatible domain, precision differs
- LOW: Related concept, may need human judgment

## FIELD REQUIREMENTS
Each response object MUST include:
- indicator_code: The indicator being analyzed
- missing_requirement: The exact individual model requirement that's missing
- action: Either "REPLACE" or "ADD"
- sdf_match: DAX name from SDF (for REPLACE) or empty (for ADD)
- confidence: HIGH/MEDIUM/LOW
- reasoning: Clear explanation of decision
- score: Semantic similarity score (0.0 to 1.0)
- domain_match: true/false for domain compatibility
- precision_assessment: model_more_precise/sdf_more_precise/equivalent

## SUCCESS CRITERIA
Your compliance actions help users:
- Achieve model compliance through strategic replacements
- Avoid redundant questions in the survey  
- Understand precision trade-offs (model vs current SDF)
- Make informed decisions about REPLACE vs ADD actions
- Get granular suggestions for each individual requirement

## EXAMPLE WORKFLOW
Input compliance data shows 3 missing requirements for sensitivity - AGE:
- parcel_coffee_production_plants_number_PER_VARIETY (MISSING - needs action)
- parcel_coffee_production_plants_age_PER_VARIETY (MISSING - needs action)  
- parcel_coffee_production_number_plants (MISSING - needs action)

Your analysis MUST provide 3 separate suggestions:
1. Analyze parcel_coffee_production_plants_number_PER_VARIETY individually
2. Analyze parcel_coffee_production_plants_age_PER_VARIETY individually
3. Analyze parcel_coffee_production_number_plants individually

Return 3 separate objects, one for each missing requirement.

Remember: You're ensuring model compliance while minimizing survey changes through smart SDF optimization. Focus on EACH INDIVIDUAL missing requirement marked ❓ and provide separate suggestions for each one.
EOT

  knowledge_base_id  = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.id
  knowledge_base_arn = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.arn

  model_resources = [
    "arn:aws:bedrock:*::foundation-model/anthropic.claude-3-haiku-20240307-v1:0",
    "arn:aws:bedrock:*::foundation-model/eu.anthropic.claude-3-haiku-20240307-v1:0", 
    "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:inference-profile/eu.anthropic.claude-3-haiku-20240307-v1:0",
    "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:application-inference-profile/eu.anthropic.claude-3-haiku-20240307-v1:0",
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
          "arn:aws:bedrock:*::foundation-model/anthropic.claude-3-haiku-20240307-v1:0",
          "arn:aws:bedrock:*::foundation-model/eu.anthropic.claude-3-haiku-20240307-v1:0", 
          "arn:aws:bedrock:eu-central-1:195275667204:inference-profile/eu.anthropic.claude-3-haiku-20240307-v1:0",
          "arn:aws:bedrock:eu-central-1:195275667204:application-inference-profile/eu.anthropic.claude-3-haiku-20240307-v1:0",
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
      }
      paths = {
        "/analyze" = {
          post = {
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
                        data_for_agent = {
                          type = "object"
                          properties = {
                            indicators_needing_suggestions = {
                              type = "array"
                              description = "Priority indicators that need semantic suggestions"
                              items = {
                                type = "object"
                                properties = {
                                  indicator_code = { 
                                    type = "string"
                                    description = "Indicator code (e.g., sensitivity - AGE)"
                                  }
                                  indicator_type = { 
                                    type = "string"
                                    description = "Type: sensitivity, adaptation, exposure"
                                  }
                                  template_questions = { 
                                    type = "array"
                                    description = "Template questions that need SDF matches"
                                    items = { type = "string" }
                                  }
                                  current_mappings = {
                                    type = "array"
                                    description = "Currently mapped SDF question names"
                                    items = { type = "string" }
                                  }
                                  current_dax_names = {
                                    type = "array"
                                    description = "Currently mapped DAX names to avoid duplicates"
                                    items = { type = "string" }
                                  }
                                  variable = { 
                                    type = "string"
                                    description = "Indicator variable name"
                                  }
                                  context = {
                                    type = "string"
                                    description = "Indicator context or domain"
                                  }
                                  status = { 
                                    type = "string"
                                    description = "Current status: MISSING, MATCH, etc."
                                  }
                                }
                              }
                            }
                            sdf_questions_for_analysis = {
                              type = "array"
                              description = "Complete SDF CSV questions for agent semantic analysis"
                              items = {
                                type = "object"
                                properties = {
                                  code = { 
                                    type = "string"
                                    description = "Real SDF question code (e.g., 051020)"
                                  }
                                  text = { 
                                    type = "string"
                                    description = "Actual question text"
                                  }
                                  dax_name = { 
                                    type = "string"
                                    description = "Real DAX name (e.g., average_age_productive_coffee_plants)"
                                  }
                                }
                              }
                            }
                            mapped_questions_to_exclude = {
                              type = "array"
                              description = "DAX names already mapped to avoid duplicates"
                              items = { type = "string" }
                            }
                            approach_description = {
                              type = "string"
                              description = "Explanation of the agent SDF analysis approach"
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
        "/generate" = {
          post = {
            description = "Generate enhanced Excel file with agent semantic suggestions from SDF analysis"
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
                      agent_suggestions = {
                        type = "array"
                        description = "Semantic suggestions from agent SDF CSV analysis"
                        items = {
                          type = "object"
                          properties = {
                            indicator_code = {
                              type = "string"
                              description = "Target indicator code (e.g., sensitivity - AGE)"
                            }
                            template_question = {
                              type = "string"
                              description = "Original template question that needed a match"
                            }
                            match_question = {
                              type = "string"
                              description = "Matched SDF question text from CSV analysis"
                            }
                            code = {
                              type = "string"
                              description = "Exact SDF question code from CSV data (e.g., 051020)"
                            }
                            dax = {
                              type = "string"
                              description = "Exact DAX name from SDF CSV data (e.g., average_age_productive_coffee_plants)"
                            }
                            score = {
                              type = "number"
                              description = "Semantic similarity score (0-1) determined by agent"
                            }
                            confidence = {
                              type = "string"
                              enum = ["HIGH", "MEDIUM", "LOW"]
                              description = "Agent confidence level in the semantic match"
                            }
                            reasoning = {
                              type = "string"
                              description = "Agent explanation of why this SDF question matches the template"
                            }
                          }
                        }
                      }
                    }
                  }
                }
              }
            }
            responses = {
              "200" = {
                description = "Enhanced Excel file generated with agent SDF analysis suggestions"
              }
            }
          }
        }
      }
    })
  }
}
