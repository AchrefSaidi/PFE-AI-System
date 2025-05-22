resource "random_password" "db_credentials" {
  length  = 16
  special = false
}

resource "random_string" "db_username" {
  length  = 8
  special = false
  upper   = false
  numeric = true
}

resource "aws_secretsmanager_secret" "db_credentials" {
  name = "dbi-agents-db-credentials-${terraform.workspace}"
}

resource "aws_secretsmanager_secret_version" "db_credentials" {
  secret_id = aws_secretsmanager_secret.db_credentials.id
  secret_string = jsonencode({
    username = random_string.db_username.result
    password = random_password.db_credentials.result
  })
}

resource "aws_rds_cluster" "dbi_agents_db" {
  cluster_identifier     = "dbi-agents-db-${terraform.workspace}"
  engine                 = "aurora-postgresql"
  engine_version         = "15.10"
  database_name          = "dbi_agents_default_db"
  master_username        = jsondecode(aws_secretsmanager_secret_version.db_credentials.secret_string).username
  master_password        = jsondecode(aws_secretsmanager_secret_version.db_credentials.secret_string).password
  db_subnet_group_name   = aws_db_subnet_group.dbi_agents_db_subnet_group.name
  vpc_security_group_ids = [aws_security_group.dbi_agents_db.id]
  skip_final_snapshot    = true
  storage_encrypted      = true
  enable_http_endpoint   = true


  serverlessv2_scaling_configuration {
    min_capacity = 0
    max_capacity = 2.0
    seconds_until_auto_pause = 3600
  }

  db_cluster_parameter_group_name = aws_rds_cluster_parameter_group.dbi_agents_db_pg.name
}

resource "aws_rds_cluster_instance" "dbi_agents_db_instance" {
  identifier         = "dbi-agents-db-instance-${terraform.workspace}"
  cluster_identifier = aws_rds_cluster.dbi_agents_db.id
  engine             = "aurora-postgresql"
  engine_version     = "15.10"
  instance_class     = "db.serverless"
}

resource "aws_rds_cluster_parameter_group" "dbi_agents_db_pg" {
  name   = "dbi-agents-db-pg-${terraform.workspace}"
  family = "aurora-postgresql15"
  parameter {
    name         = "shared_preload_libraries"
    value        = "pg_stat_statements,pg_similarity,pg_prewarm"
    apply_method = "pending-reboot"
  }
}

resource "aws_db_subnet_group" "dbi_agents_db_subnet_group" {
  name       = "dbi-agents-aurora-db-group-${terraform.workspace}"
  subnet_ids = module.vpc.database_subnets

  tags = {
    Name = "dbi-agents-db-subnet-group-${terraform.workspace}"
  }
}

resource "null_resource" "update_db_credentials_secret" {
  triggers = {
    cluster_endpoint = aws_rds_cluster.dbi_agents_db.endpoint
    cluster_name     = aws_rds_cluster.dbi_agents_db.database_name
    cluster_arn      = aws_rds_cluster.dbi_agents_db.arn
    secret_arn       = aws_secretsmanager_secret.db_credentials.arn
  }

  provisioner "local-exec" {
    command = <<-EOF
      aws secretsmanager update-secret \
        --secret-id ${aws_secretsmanager_secret.db_credentials.id} \
        --secret-string '${jsonencode({
          username           = random_string.db_username.result
          password           = random_password.db_credentials.result
          database_endpoint  = aws_rds_cluster.dbi_agents_db.endpoint
          database_name      = aws_rds_cluster.dbi_agents_db.database_name
          cluster_arn        = aws_rds_cluster.dbi_agents_db.arn,
          secret_arn         = aws_secretsmanager_secret.db_credentials.arn
        })}'
    EOF
  }

  depends_on = [aws_rds_cluster.dbi_agents_db,
  aws_secretsmanager_secret_version.db_credentials
  ]
}
