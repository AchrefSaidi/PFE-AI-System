output "agent_id" {
  description = "The ID of the Bedrock agent"
  value       = aws_bedrockagent_agent.this.id
}

output "agent_name" {
  description = "The name of the Bedrock agent"
  value       = aws_bedrockagent_agent.this.agent_name
}

output "agent_alias_id" {
  description = "The alias ID of the Bedrock agent"
  value       = var.create_alias ? aws_bedrockagent_agent_alias.this[0].agent_alias_id : null
}
output "agent_alias_arn" {
  description = "The ARN of the Bedrock agent alias"
  value       = var.create_alias ? aws_bedrockagent_agent_alias.this[0].agent_alias_arn : null
}

output "agent_role_name" {
  description = "The name of the IAM role created for the agent"
  value       = aws_iam_role.agent.name
}
