variable "aws_region" {
  type        = string
  description = "the default aws region for creating resoruces"
}
variable "ecr_repository_name" {
  description = "name of the ECR repository"
  type        = string
}

variable "image_tag_mutability" {
  description = "make image tag immutable"
  type        = string
}

variable "encryption_type" {
  description = "the encryption type of the ECR repository"
  type        = string
}
