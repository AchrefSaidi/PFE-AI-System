module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "5.19.0"

  name = "dbi-agents-${terraform.workspace}"
  cidr = var.vpc_cidr_block

  azs              = ["eu-central-1a", "eu-central-1b"]
  private_subnets  = ["10.0.1.0/24", "10.0.2.0/24"]
  public_subnets   = ["10.0.101.0/24", "10.0.102.0/24"]
  database_subnets = ["10.0.3.0/24", "10.0.4.0/24"]

  create_database_subnet_group = true
  enable_nat_gateway           = true
  single_nat_gateway           = true
  enable_vpn_gateway           = false
  enable_dns_hostnames         = true
  enable_dns_support           = true

  tags = {
    Name        = "dbi-agents-${terraform.workspace}"
    Environment = terraform.workspace
  }
}

resource "aws_security_group" "dbi_agents_app" {
  name_prefix = "dbi-agents-app-${terraform.workspace}"
  vpc_id      = module.vpc.vpc_id

  egress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  egress {
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = module.vpc.database_subnets_cidr_blocks
  }

  tags = {
    Name        = "dbi-agents-app-${terraform.workspace}"
    Environment = terraform.workspace
  }
}

resource "aws_security_group" "dbi_agents_db" {
  name        = "dbi-agents-db-${terraform.workspace}"
  description = "Allow only application to access RDS"
  vpc_id      = module.vpc.vpc_id

  ingress {
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.dbi_agents_app_runner.id]
  }

  # ingress {
  #   from_port   = 5432
  #   to_port     = 5432
  #   protocol    = "tcp"
  #   cidr_blocks = ["0.0.0.0/0"] # Temporary
  # }


  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name        = "dbi-agents-db-${terraform.workspace}"
    Environment = terraform.workspace
  }
}
