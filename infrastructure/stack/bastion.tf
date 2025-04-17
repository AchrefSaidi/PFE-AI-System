resource "aws_instance" "dbi_agents_bastion" {
  ami                         = "ami-03250b0e01c28d196"
  instance_type               = "t2.micro"
  subnet_id                   = module.vpc.public_subnets[0]
  key_name                    = aws_key_pair.dbi_agents_bastion.key_name
  associate_public_ip_address = true
  vpc_security_group_ids      = [aws_security_group.dbi_agents_bastion.id]
  iam_instance_profile        = aws_iam_instance_profile.dbi_agents_bastion.name
  user_data                   = <<-EOF
    #!/bin/bash
    set -e
    # Update system packages
    apt update && apt upgrade -y
    # Install PostgreSQL client
    apt install -y postgresql-client
  EOF

  tags = {
    Name        = "dbi-agents-bastion-${terraform.workspace}"
    Environment = "dev"
  }
}

resource "aws_security_group" "dbi_agents_bastion" {
  name        = "dbi-agents-bastion-${terraform.workspace}"
  description = "Security group for Bastion Host"
  vpc_id      = module.vpc.vpc_id

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group_rule" "allow_bastion_rds" {
  type                     = "ingress"
  from_port                = 5432
  to_port                  = 5432
  protocol                 = "tcp"
  security_group_id        = aws_security_group.dbi_agents_db.id
  source_security_group_id = aws_security_group.dbi_agents_bastion.id
}

resource "tls_private_key" "dbi_agents_bastion" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "aws_key_pair" "dbi_agents_bastion" {
  key_name   = "dbi-agents-bastion-${terraform.workspace}"
  public_key = tls_private_key.dbi_agents_bastion.public_key_openssh
}

resource "aws_secretsmanager_secret" "dbi_agents_bastion" {
  name = "dbi-agents-bastion-${terraform.workspace}"
}

resource "aws_secretsmanager_secret_version" "dbi_agents_bastion" {
  secret_id     = aws_secretsmanager_secret.dbi_agents_bastion.id
  secret_string = tls_private_key.dbi_agents_bastion.private_key_pem
}

resource "aws_iam_role" "dbi_agents_bastion_ssm" {
  name = "dbi-agents-bastion-ssm-${terraform.workspace}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Action    = "sts:AssumeRole",
        Effect    = "Allow",
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "ssm_attachment" {
  role       = aws_iam_role.dbi_agents_bastion_ssm.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "dbi_agents_bastion" {
  name = "dbi-agents-bastion-${terraform.workspace}"
  role = aws_iam_role.dbi_agents_bastion_ssm.name
}
