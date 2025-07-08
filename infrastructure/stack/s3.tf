resource "aws_s3_bucket" "dbi_agents_knowledgebase" {
  bucket = "${var.environment}-${var.knowledgebase_name}"

  tags = {
    Name        = "${var.environment}-${var.knowledgebase_name}"
    Environment = var.environment
  }
}

resource "aws_s3_bucket_public_access_block" "dbi_agents_knowledgebase" {
  bucket = aws_s3_bucket.dbi_agents_knowledgebase.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "dbi_agents_knowledgebase" {
  bucket = aws_s3_bucket.dbi_agents_knowledgebase.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_cors_configuration" "dbi_agents_knowledgebase" {
  bucket = aws_s3_bucket.dbi_agents_knowledgebase.id

  cors_rule {
    allowed_methods = ["GET", "POST", "PUT"]
    allowed_origins = [
      "http://localhost:3000",
      "https://*.${var.aws_region}.awsapprunner.com"
    ]
    allowed_headers = ["*"]
  }
}

resource "aws_s3_bucket_versioning" "dbi_agents_knowledgebase" {
  bucket = aws_s3_bucket.dbi_agents_knowledgebase.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "dbi_agents_knowledgebase" {
  bucket = aws_s3_bucket.dbi_agents_knowledgebase.id

  rule {
    id     = "noncurrent-version-expiration"
    status = "Enabled"

    filter {
      prefix = ""
    }
    noncurrent_version_expiration {
      noncurrent_days = 30
    }
  }
}
