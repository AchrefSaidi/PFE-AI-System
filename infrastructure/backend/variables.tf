variable "aws_region" {
  type        = string
  description = "the default aws region for creating resoruces"
}
variable "s3_bucket_backend" {
  description = "the name of the S3 bucket for storing Terraform state."
  type        = string
}
