output "database_url" {
  description = "The URL of the database"
  value       = aws_rds_cluster.dbi_agents_db.endpoint
}

output "database_username" {
  description = "The username for the database"
  value       = jsondecode(aws_secretsmanager_secret_version.db_credentials.secret_string).username
  sensitive   = true
}

output "database_password" {
  description = "The password for the database"
  value       = jsondecode(aws_secretsmanager_secret_version.db_credentials.secret_string).password
  sensitive = true
}

output "database_name" {
  description = "The name of the database"
  value       = aws_rds_cluster.dbi_agents_db.database_name
}
