variable "agent_name" {
  description = "Name of the Bedrock agent"
  type        = string
}

variable "environment" {
  description = "Environment name"
  type        = string
}

variable "foundation_model" {
  description = "Foundation model identifier"
  type        = string
}

variable "instruction" {
  description = "Instructions for the Bedrock agent"
  type        = string
}

variable "model_resources" {
  description = "List of model resource ARNs the agent can access"
  type        = list(string)
}

variable "description" {
  description = "Description of the Bedrock agent"
  type        = string
  default     = ""
}

variable "idle_session_ttl_in_seconds" {
  description = "Idle session TTL in seconds"
  type        = number
  default     = 1800
}

variable "knowledge_base_id" {
  description = "Knowledge base ID to associate with the agent"
  type        = string
  default     = null
}

variable "knowledge_base_arn" {
  description = "Knowledge base ARN for IAM permissions"
  type        = string
  default     = null
}

variable "s3_bucket_arns" {
  description = "List of S3 bucket ARNs the agent can access"
  type        = list(string)
  default     = []
}

variable "create_alias" {
  description = "Create an agent alias"
  type        = bool
  default     = false
}

variable "alias_name" {
  description = "Name for the agent alias"
  type        = string
  default     = "dbi-agents"
}

variable "tags" {
  description = "Additional tags to apply to all resources"
  type        = map(string)
  default     = {}
}

variable "agent_collaboration" {
  description = "Agent collaboration mode (DISABLED, SUPERVISOR, or SUPERVISOR_ROUTER)"
  type        = string
  default     = "DISABLED"
  
  validation {
    condition = contains(["DISABLED", "SUPERVISOR", "SUPERVISOR_ROUTER"], var.agent_collaboration)
    error_message = "agent_collaboration must be one of: DISABLED, SUPERVISOR, SUPERVISOR_ROUTER"
  }
}

variable "prepare_agent" {
  description = "Whether to prepare the agent after creation/update"
  type        = bool
  default     = true
}

variable "allow_supervisor_invoke" {
  description = "Allow supervisor agents to invoke this agent"
  type        = bool
  default     = false
}

variable "supervisor_agent_arns" {
  description = "List of supervisor agent ARNs allowed to invoke this agent"
  type        = list(string)
  default     = []
}
