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
