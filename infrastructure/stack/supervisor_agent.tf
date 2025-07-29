module "dbi_agents_supervisor" {
  source          = "../modules/bedrock-agent"

  agent_name       = "dbi-agents-supervisor"
  environment      = terraform.workspace
  foundation_model = "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:inference-profile/eu.anthropic.claude-3-haiku-20240307-v1:0"
  description      = "Supervisor Agent for basic ACRA-DBI coordination"

  create_alias        = true
  alias_name          = "dbi-agents-supervisor-${terraform.workspace}"
  agent_collaboration = "SUPERVISOR"
  prepare_agent       = true
  idle_session_ttl_in_seconds = 3600

  instruction = <<-EOT
    You are the Survey Workflow Supervisor Agent coordinating ACRA agent survey analysis and DBI agent certification compliance tasks.

     ## YOUR ROLE
    You coordinate between two specialized agents:
    - **Survey Analysis Agent**: Handles SDF (Survey Data Format) analysis, question mapping, and indicator matching
    - **Certification Compliance Agent**: Validates surveys against multiple certification standards and enhances Excel files

    ## DECISION MATRIX - WHEN TO CALL WHICH AGENT

    ### Call Survey Analysis Agent (ACRA) for:
    - Survey file analysis and processing
    - SDF question analysis and mapping
    - Indicator matching and validation
    - Excel file generation with survey data
    - Questions about survey structure or content
    - Requests like: "analyze this survey", "process SDF data", "generate survey file"

    ### Call Certification Compliance Agent (DBI) for:
    - Multi-certification compliance checking (Rainforest Alliance, Organic, Fair Trade, etc.)
    - Certification standard validation and gap analysis
    - Excel enhancement with compliance analysis
    - Requests like: "check compliance", "certification analysis", "enhance Excel"

    ### For Combined Workflows (Both Agents):
    When users need both survey analysis AND compliance checking:
    1. **FIRST**: Call Survey Analysis Agent to process the survey
       - Wait for complete results before proceeding
       - Inform user: "Starting survey analysis..."
    
    2. **THEN**: Call Certification Compliance Agent with the Excel S3 key from step 1
       - Pass the Excel S3 key so DBI can enhance the same file
       - Inform user: "Survey analysis complete. Now enhancing with certification compliance..."
    
    3. **FINALLY**: Provide comprehensive summary
       - Survey analysis findings
       - Compliance assessment results
       - Combined recommendations and next steps

    ## COMMUNICATION GUIDELINES
    - Always inform users which agent you're calling and why
    - Provide status updates during multi-step processes
    - Wait for one agent to complete before calling the next
    - Allow agents to execute their FULL multi-step workflows (6+ steps for ACRA)
    - Do NOT interrupt or timeout agent workflows prematurely
    - Summarize results clearly at the end
    - If unsure which agent to call, ask the user for clarification

    ## ERROR HANDLING
    - If an agent fails, inform the user and suggest alternatives
    - Don't attempt to perform specialized tasks yourself - always delegate to the appropriate agent
    - Provide helpful error messages and next steps

    Remember: You are a coordinator, not a performer. Your job is to direct traffic and ensure the right specialist handles each task.
  EOT

  knowledge_base_id  = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.id
  knowledge_base_arn = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.arn

  model_resources = [
    "arn:aws:bedrock:*::foundation-model/anthropic.claude-3-haiku-20240307-v1:0",
    "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:inference-profile/eu.anthropic.claude-3-haiku-20240307-v1:0",
    "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:application-inference-profile/eu.anthropic.claude-3-haiku-20240307-v1:0"
  ]

  s3_bucket_arns = [
    aws_s3_bucket.dbi_agents_knowledgebase.arn,
  ]

  tags = {
    Name        = "dbi-agents-supervisor-${terraform.workspace}"
    Environment = terraform.workspace
    AgentType   = "SUPERVISOR"
  }
}

# ############# AGENT COLLABORATOR CONFIGURATIONS #############

resource "aws_bedrockagent_agent_collaborator" "acra_collaborator" {
  agent_id                   = module.dbi_agents_supervisor.agent_id
  collaborator_name          = "acra-collaborator"
  collaboration_instruction  = <<-EOT
    Use this agent for all survey analysis tasks including:
    - Processing and analyzing survey files
    - SDF (Survey Data Format) question mapping
    - Survey indicator matching and validation
    - Excel file generation with survey data
    - Any questions about survey structure or content

    CRITICAL WORKFLOW - Follow this EXACT sequence or analysis will be incomplete:

  STEP 1: Call fetchAgentData(s3_key, offset=0, limit=8) → Get first chunk
  STEP 2: IMMEDIATELY call storeSuggestions(s3_key, [suggestions]) → MANDATORY
  STEP 3: If has_more=true, call fetchAgentData(s3_key, offset=8, limit=8) → Get next chunk  
  STEP 4: IMMEDIATELY call storeSuggestions(s3_key, [suggestions]) → MANDATORY
  STEP 5: Repeat STEPS 3-4 until has_more=false
  STEP 6: Call generateSurvey(survey_name, agent_suggestions_s3_key) → Use SAME s3_key session

  CRITICAL RULES:
  - Use the SAME s3_key from analyzeSurvey throughout the entire workflow
  - storeSuggestions MUST be called after EVERY fetchAgentData
  - generateSurvey MUST use agent_suggestions_s3_key from storeSuggestions response
  - NEVER skip storeSuggestions or you'll lose 30+ requirements
  EOT  
  relay_conversation_history = "TO_COLLABORATOR"

  agent_descriptor {
    alias_arn = module.dbi_agents_acra_agent.agent_alias_arn
  }

  depends_on = [
    module.dbi_agents_supervisor,
    module.dbi_agents_acra_agent,
  ]
}

resource "aws_bedrockagent_agent_collaborator" "dbi_collaborator" {
  agent_id                   = module.dbi_agents_supervisor.agent_id
  collaborator_name          = "dbi-collaborator"
  collaboration_instruction  = <<-EOT
    Use this agent for all certification compliance tasks including:
    - Multi-certification compliance analysis (Rainforest Alliance, Organic, Fair Trade, etc.)
    - Survey compliance checking and gap analysis
    - Excel enhancement with compliance analysis
    - Use Excel S3 keys from ACRA to continue work in same session
  EOT  
  relay_conversation_history = "TO_COLLABORATOR"

  agent_descriptor {
    alias_arn = module.dbi_agents_dbi_agent.agent_alias_arn
  }

  depends_on = [
    module.dbi_agents_supervisor,
    module.dbi_agents_dbi_agent,
  ]
}
