resource "aws_apprunner_vpc_connector" "dbi_agents" {
  vpc_connector_name = "dbi-agents-vpc-${terraform.workspace}"
  subnets           = module.vpc.private_subnets
  security_groups   = [aws_security_group.dbi_agents_app_runner.id]
}

resource "aws_apprunner_service" "dbi_agents" {
  service_name = "dbi-agents-${terraform.workspace}"

  source_configuration {
    image_repository {
      image_identifier      = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${var.aws_region}.amazonaws.com/dbi-agents-app:dev-DBI-AGENTS-cbfa68cb5f2205d4e9aa9f09c25de35d3b76843d8fbb02d6853338af6211c70c"
      image_repository_type = "ECR"
      
      image_configuration {
        port = "3000"
        
        runtime_environment_variables = {
          NODE_ENV          = "development"
          AWS_REGION        = var.aws_region
          KNOWLEDGE_BASE_ID = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.id
          S3_BUCKET         = aws_s3_bucket.dbi_agents_knowledgebase.bucket
          AWS_S3_BUCKET     = aws_s3_bucket.dbi_agents_knowledgebase.bucket
          DATABASE_URL      = "postgresql://${jsondecode(aws_secretsmanager_secret_version.db_credentials.secret_string).username}:${jsondecode(aws_secretsmanager_secret_version.db_credentials.secret_string).password}@${aws_rds_cluster.dbi_agents_db.endpoint}:5432/${aws_rds_cluster.dbi_agents_db.database_name}"
          HOSTNAME          = "0.0.0.0"
          PORT              = "3000"
          BEDROCK_ACRA_AGENT_ID           = module.dbi_agents_acra_agent.agent_id
          BEDROCK_ACRA_AGENT_ALIAS_ID     = module.dbi_agents_acra_agent.agent_alias_id
          XRAY_TRACING_ENABLED = "true"
        }
      }
    }
    
    authentication_configuration {
      access_role_arn = aws_iam_role.dbi_agents_app_runner_access.arn
    }
    
    auto_deployments_enabled = false
  }

  instance_configuration {
    cpu               = "1024"
    memory            = "2048"
    instance_role_arn = aws_iam_role.dbi_agents_app_runner_instance.arn
  }

  network_configuration {
    ingress_configuration {
      is_publicly_accessible = true
    }
    
    egress_configuration {
      egress_type       = "VPC"
      vpc_connector_arn = aws_apprunner_vpc_connector.dbi_agents.arn
    }
  }

  observability_configuration {
    observability_configuration_arn = aws_apprunner_observability_configuration.dbi_agents.arn
    observability_enabled           = true
  }
  
  tags = {
    Name        = "dbi-agents-${terraform.workspace}"
    Environment = terraform.workspace
  }

  depends_on = [
  aws_apprunner_vpc_connector.dbi_agents,
  aws_security_group_rule.dbi_agents_allow_app_runner_to_rds,
  aws_rds_cluster_instance.dbi_agents_db_instance,
  module.dbi_agents_acra_agent
  ]
}

resource "aws_iam_role" "dbi_agents_app_runner_instance" {
  name = "dbi-agents-app-runner-instance-${terraform.workspace}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "tasks.apprunner.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "dbi_agents_app_runner_instance" {
  name = "dbi-agents-app-runner-instance-${terraform.workspace}"
  role = aws_iam_role.dbi_agents_app_runner_instance.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid = "BedrockAgentInvoke"
        Effect = "Allow"
        Action = [
          "bedrock-agent-runtime:InvokeAgent",
          "bedrock:InvokeAgent",
          "bedrock-agent:InvokeAgent"
        ]
        Resource = [
          "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:agent-alias/*"
        ]
      },
      {
        Sid = "BedrockModelInvoke"
        Effect = "Allow"
        Action = [
          "bedrock:InvokeModel"
        ]
        Resource = [
          "arn:aws:bedrock:${var.aws_region}::foundation-model/*"
        ]
      },
      {
        Sid = "S3Access"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:ListBucket"
        ]
        Resource = [
          aws_s3_bucket.dbi_agents_knowledgebase.arn,
          "${aws_s3_bucket.dbi_agents_knowledgebase.arn}/*"
        ]
      },
    ]
  })
}

resource "aws_iam_role" "dbi_agents_app_runner_access" {
  name = "dbi-agents-app-runner-access-${terraform.workspace}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "build.apprunner.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "dbi_agents_app_runner_access" {
  role       = aws_iam_role.dbi_agents_app_runner_access.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSAppRunnerServicePolicyForECRAccess"
}

resource "aws_iam_role_policy" "dbi_agents_app_runner_ecr" {
  name = "dbi-agents-app-runner-ecr-${terraform.workspace}"
  role = aws_iam_role.dbi_agents_app_runner_access.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ecr:GetAuthorizationToken",
          "ecr:BatchCheckLayerAvailability",
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage"
        ]
        Resource = [
          "arn:aws:ecr:${var.aws_region}:${data.aws_caller_identity.current.account_id}:repository/dbi-agents-app"
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "ecr:GetAuthorizationToken"
        ]
        Resource = "*"
      }
    ]
  })
}

resource "aws_security_group" "dbi_agents_app_runner" {
  name_prefix = "dbi-agents-app-runner-${terraform.workspace}"
  vpc_id      = module.vpc.vpc_id

  egress {
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = module.vpc.database_subnets_cidr_blocks
  }

  egress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name        = "dbi-agents-app-runner-${terraform.workspace}"
    Environment = terraform.workspace
  }
}

resource "aws_security_group_rule" "dbi_agents_allow_app_runner_to_rds" {
  type                     = "ingress"
  from_port                = 5432
  to_port                  = 5432
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.dbi_agents_app_runner.id
  security_group_id        = aws_security_group.dbi_agents_db.id
}

resource "aws_apprunner_observability_configuration" "dbi_agents" {
  observability_configuration_name = "dbi-agents-observability-${terraform.workspace}"

  trace_configuration {
    vendor = "AWSXRAY"
  }

  tags = {
    Name        = "dbi-agents-observability-${terraform.workspace}"
    Environment = terraform.workspace
  }
}
