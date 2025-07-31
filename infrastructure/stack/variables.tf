variable "aws_region" {
  type        = string
  description = "the default aws region for creating resoruces"
}

variable "knowledgebase_name" {
  type        = string
  description = "the name of the s3 bucket for the knowledgebase"
}

variable "environment" {
  type        = string
  description = "the deployment environment (dev, staging, prod)"
}

variable "vpc_cidr_block" {
  type        = string
  description = "the CIDR block for VPC"
}

variable "container_image_uri" {
  description = "ECR image URI for the DBI agents container"
  type        = string
  default     = "195275667204.dkr.ecr.eu-central-1.amazonaws.com/dbi-agents-app:dev-DBI-AGENTS-1415b2e6017324dd4b29bcad120bb3b7493b16c5571b20e8590cf070b15fd97d"
}
