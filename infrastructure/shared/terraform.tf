terraform {
  required_version = ">= 1.10.5"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
  backend "s3" {
      bucket         = "dbiagents-backend-state"
      key            = "shared/s3/terraform.tfstate"
      region         = "eu-central-1"
      use_lockfile   = true
      encrypt        = true
    }
  }
