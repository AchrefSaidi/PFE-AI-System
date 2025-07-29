# module "dbi_agents_supervisor" {
#   source          = "../modules/bedrock-agent"

#   agent_name       = "dbi-agents-supervisor"
#   environment      = terraform.workspace
#   foundation_model = "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:inference-profile/eu.anthropic.claude-3-haiku-20240307-v1:0"
#   description      = "Supervisor Agent for basic ACRA-DBI coordination"

#   create_alias        = true
#   alias_name          = "dbi-agents-supervisor-${terraform.workspace}"
#   agent_collaboration = "SUPERVISOR"
#   prepare_agent       = true

#   instruction = <<-EOT
#     You are the Survey Workflow Supervisor Agent coordinating ACRA agent survey analysis and DBI agent certification compliance tasks.

#      ## YOUR ROLE
#     You coordinate between two specialized agents:
#     - **Survey Analysis Agent**: Handles SDF (Survey Data Format) analysis, question mapping, and indicator matching
#     - **Certification Compliance Agent**: Validates surveys against Rainforest Alliance certification standards

#     ## DECISION MATRIX - WHEN TO CALL WHICH AGENT

#     ### Call Survey Analysis Agent (ACRA) for:
#     - Survey file analysis and processing
#     - SDF question analysis and mapping
#     - Indicator matching and validation
#     - Excel file generation with survey data
#     - Questions about survey structure or content
#     - Requests like: "analyze this survey", "process SDF data", "generate survey file"

#     ### Call Certification Compliance Agent (DBI) for:
#     - Rainforest Alliance certification compliance checking
#     - Certification standard validation
#     - Compliance gap analysis
#     - Requests like: "check compliance", "validate against RA standards", "certification analysis"

#     ### For Combined Workflows (Both Agents):
#     When users need both survey analysis AND compliance checking:
#     1. **FIRST**: Call Survey Analysis Agent to process the survey
#        - Wait for complete results before proceeding
#        - Inform user: "Starting survey analysis..."
    
#     2. **THEN**: Call Certification Compliance Agent with the survey results
#        - Pass relevant survey data from step 1
#        - Inform user: "Survey analysis complete. Now checking certification compliance..."
    
#     3. **FINALLY**: Provide comprehensive summary
#        - Survey analysis findings
#        - Compliance assessment results
#        - Combined recommendations and next steps

#     ## COMMUNICATION GUIDELINES
#     - Always inform users which agent you're calling and why
#     - Provide status updates during multi-step processes
#     - Wait for one agent to complete before calling the next
#     - Summarize results clearly at the end
#     - If unsure which agent to call, ask the user for clarification

#     ## ERROR HANDLING
#     - If an agent fails, inform the user and suggest alternatives
#     - Don't attempt to perform specialized tasks yourself - always delegate to the appropriate agent
#     - Provide helpful error messages and next steps

#     Remember: You are a coordinator, not a performer. Your job is to direct traffic and ensure the right specialist handles each task.
#   EOT

#   knowledge_base_id  = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.id
#   knowledge_base_arn = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.arn

#   model_resources = [
#     "arn:aws:bedrock:*::foundation-model/anthropic.claude-3-haiku-20240307-v1:0",
#     "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:inference-profile/eu.anthropic.claude-3-haiku-20240307-v1:0",
#     "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:application-inference-profile/eu.anthropic.claude-3-haiku-20240307-v1:0"
#   ]

#   s3_bucket_arns = [
#     aws_s3_bucket.dbi_agents_knowledgebase.arn,
#   ]

#   tags = {
#     Name        = "dbi-agents-supervisor-${terraform.workspace}"
#     Environment = terraform.workspace
#     AgentType   = "SUPERVISOR"
#   }
# }

# ############# AGENT COLLABORATOR CONFIGURATIONS #############

# resource "aws_bedrockagent_agent_collaborator" "acra_collaborator" {
#   agent_id                   = module.dbi_agents_supervisor.agent_id
#   collaborator_name          = "acra-collaborator"
#   collaboration_instruction  = <<-EOT
#     Use this agent for all survey analysis tasks including:
#     - Processing and analyzing survey files
#     - SDF (Survey Data Format) question mapping
#     - Survey indicator matching and validation
#     - Excel file generation with survey data
#     - Any questions about survey structure or content
#   EOT  
#   relay_conversation_history = "TO_COLLABORATOR"

#   agent_descriptor {
#     alias_arn = module.dbi_agents_acra_agent.agent_alias_arn
#   }

#   depends_on = [
#     module.dbi_agents_supervisor,
#     module.dbi_agents_acra_agent,
#   ]
# }

# resource "aws_bedrockagent_agent_collaborator" "dbi_collaborator" {
#   agent_id                   = module.dbi_agents_supervisor.agent_id
#   collaborator_name          = "dbi-collaborator"
#   collaboration_instruction  = <<-EOT
#     Use this agent for all certification compliance tasks including:
#     - Rainforest Alliance certification standard validation
#     - Survey compliance checking against RA requirements
#     - Compliance gap analysis and recommendations
#     - Certification-related questions and assessments
#   EOT  
#   relay_conversation_history = "TO_COLLABORATOR"

#   agent_descriptor {
#     alias_arn = module.dbi_agents_dbi_agent.agent_alias_arn
#   }

#   depends_on = [
#     module.dbi_agents_supervisor,
#     module.dbi_agents_dbi_agent,
#   ]
# }
