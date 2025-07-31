resource "aws_ecs_cluster" "dbi_agents" {
  name = "dbi-agents-${terraform.workspace}"

  configuration {
    execute_command_configuration {
      logging = "OVERRIDE"
      log_configuration {
        cloud_watch_log_group_name = aws_cloudwatch_log_group.dbi_agents.name
      }
    }
  }

  tags = {
    Name        = "dbi-agents-${terraform.workspace}"
    Environment = terraform.workspace
  }
}

resource "aws_cloudwatch_log_group" "dbi_agents" {
  name              = "/ecs/dbi-agents-${terraform.workspace}"
  retention_in_days = 7

  tags = {
    Name        = "dbi-agents-logs-${terraform.workspace}"
    Environment = terraform.workspace
  }
}

resource "aws_ecs_task_definition" "dbi_agents" {
  family                   = "dbi-agents-${terraform.workspace}"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "512"
  memory                   = "1024"
  execution_role_arn       = aws_iam_role.ecs_execution_role.arn
  task_role_arn           = aws_iam_role.ecs_task_role.arn

  container_definitions = jsonencode([
    {
      name  = "dbi-agents-app"
      image = var.container_image_uri
      
      portMappings = [
        {
          containerPort = 3000
          protocol      = "tcp"
        }
      ]

      environment = [
        {
          name  = "NODE_ENV"
          value = "development"
        },
        {
          name  = "AWS_REGION"
          value = var.aws_region
        },
        {
          name  = "KNOWLEDGE_BASE_ID"
          value = aws_bedrockagent_knowledge_base.dbi_agents_knowledge_base.id
        },
        {
          name  = "S3_BUCKET"
          value = aws_s3_bucket.dbi_agents_knowledgebase.bucket
        },
        {
          name  = "AWS_S3_BUCKET"
          value = aws_s3_bucket.dbi_agents_knowledgebase.bucket
        },
        {
          name  = "DATABASE_URL"
          value = "postgresql://${jsondecode(aws_secretsmanager_secret_version.db_credentials.secret_string).username}:${jsondecode(aws_secretsmanager_secret_version.db_credentials.secret_string).password}@${aws_rds_cluster.dbi_agents_db.endpoint}:5432/${aws_rds_cluster.dbi_agents_db.database_name}"
        },
        {
          name  = "HOSTNAME"
          value = "0.0.0.0"
        },
        {
          name  = "PORT"
          value = "3000"
        },
        {
          name  = "BEDROCK_ACRA_AGENT_ID"
          value = module.dbi_agents_supervisor.agent_id
        },
        {
          name  = "BEDROCK_ACRA_AGENT_ALIAS_ID"
          value = module.dbi_agents_supervisor.agent_alias_id
        },
        {
          name  = "XRAY_TRACING_ENABLED"
          value = "true"
        },
        {
          name  = "COGNITO_USER_POOL_ID"
          value = aws_cognito_user_pool.dbi_agents.id
        },
        {
          name  = "COGNITO_CLIENT_ID"
          value = aws_cognito_user_pool_client.dbi_agents.id
        },
        {
          name  = "COGNITO_REGION"
          value = var.aws_region
        }
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.dbi_agents.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "ecs"
        }
      }

      essential = true
    }
  ])

  tags = {
    Name        = "dbi-agents-task-${terraform.workspace}"
    Environment = terraform.workspace
  }
}

resource "aws_ecs_service" "dbi_agents" {
  name            = "dbi-agents-${terraform.workspace}"
  cluster         = aws_ecs_cluster.dbi_agents.id
  task_definition = aws_ecs_task_definition.dbi_agents.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = module.vpc.private_subnets
    security_groups  = [aws_security_group.dbi_agents_ecs.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.dbi_agents.arn
    container_name   = "dbi-agents-app"
    container_port   = 3000
  }

  depends_on = [aws_lb_listener.dbi_agents_main]

  tags = {
    Name        = "dbi-agents-service-${terraform.workspace}"
    Environment = terraform.workspace
  }
}

resource "aws_lb" "dbi_agents" {
  name               = "dbi-agents-${terraform.workspace}"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.dbi_agents_alb.id]
  subnets            = module.vpc.public_subnets

  idle_timeout = 900  # 15 minutes Timeout

  tags = {
    Name        = "dbi-agents-alb-${terraform.workspace}"
    Environment = terraform.workspace
  }
}

resource "aws_lb_target_group" "dbi_agents" {
  name        = "dbi-agents-${terraform.workspace}"
  port        = 3000
  protocol    = "HTTP"
  vpc_id      = module.vpc.vpc_id
  target_type = "ip"

  health_check {
    enabled             = true
    healthy_threshold   = 2
    interval            = 30
    matcher             = "200"
    path                = "/"
    port                = "traffic-port"
    protocol            = "HTTP"
    timeout             = 5
    unhealthy_threshold = 2
  }

  deregistration_delay = 300

  tags = {
    Name        = "dbi-agents-tg-${terraform.workspace}"
    Environment = terraform.workspace
  }
}

resource "aws_lb_listener" "dbi_agents_main" {
  load_balancer_arn = aws_lb.dbi_agents.arn
  port              = "80"
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.dbi_agents.arn
  }
}

resource "aws_security_group" "dbi_agents_ecs" {
  name_prefix = "dbi-agents-ecs-${terraform.workspace}"
  vpc_id      = module.vpc.vpc_id

  ingress {
    from_port       = 3000
    to_port         = 3000
    protocol        = "tcp"
    security_groups = [aws_security_group.dbi_agents_alb.id]
  }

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
    Name        = "dbi-agents-ecs-${terraform.workspace}"
    Environment = terraform.workspace
  }
}

resource "aws_security_group" "dbi_agents_alb" {
  name_prefix = "dbi-agents-alb-${terraform.workspace}"
  vpc_id      = module.vpc.vpc_id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }


  egress {
    from_port   = 3000
    to_port     = 3000
    protocol    = "tcp"
    cidr_blocks = module.vpc.private_subnets_cidr_blocks
  }

  tags = {
    Name        = "dbi-agents-alb-${terraform.workspace}"
    Environment = terraform.workspace
  }
}

resource "aws_iam_role" "ecs_task_role" {
  name = "dbi-agents-ecs-task-${terraform.workspace}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "ecs_task_policy" {
  name = "dbi-agents-ecs-task-policy-${terraform.workspace}"
  role = aws_iam_role.ecs_task_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "bedrock-agent-runtime:InvokeAgent",
          "bedrock:InvokeAgent",
          "bedrock-agent:InvokeAgent"
        ]
        Resource = [
          "arn:aws:bedrock:${var.aws_region}:*:agent-alias/*"
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "bedrock:InvokeModel"
        ]
        Resource = [
          "arn:aws:bedrock:${var.aws_region}::foundation-model/*"
        ]
      },
      {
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
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "${aws_cloudwatch_log_group.dbi_agents.arn}:*"
      },
      {
        Effect = "Allow"
        Action = [
          "cognito-idp:AdminInitiateAuth",
          "cognito-idp:AdminCreateUser",
          "cognito-idp:AdminSetUserPassword",
          "cognito-idp:AdminGetUser"
        ]
        Resource = [
          aws_cognito_user_pool.dbi_agents.arn
        ]
      }
    ]
  })
}

resource "aws_iam_role" "ecs_execution_role" {
  name = "dbi-agents-ecs-execution-${terraform.workspace}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "ecs_execution_role_policy" {
  role       = aws_iam_role.ecs_execution_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_security_group_rule" "dbi_agents_allow_ecs_to_rds" {
  type                     = "ingress"
  from_port                = 5432
  to_port                  = 5432
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.dbi_agents_ecs.id
  security_group_id        = aws_security_group.dbi_agents_db.id
}

output "dbi_agents_url" {
  value = "http://${aws_lb.dbi_agents.dns_name}"
}
