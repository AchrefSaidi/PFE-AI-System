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
