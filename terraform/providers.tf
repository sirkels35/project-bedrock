
terraform {
  required_version = ">= 1.11"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"

  # Apply the required tag to every AWS resource
  default_tags {
    tags = {
      Project = "barakat-2026-capstone"
    }
  }

  # Emulator configuration (all null, i.e. unset, when use_emulator = false)
  custom_ca_bundle = var.use_emulator ? pathexpand("~/.aws/emulator/9297/ca.pem") : null

  shared_credentials_files = var.use_emulator ? [
    pathexpand("~/.aws/emulator/9297/emulator_credentials")
  ] : null

  skip_credentials_validation = var.use_emulator ? true : null
  skip_metadata_api_check     = var.use_emulator ? true : null
  skip_region_validation      = var.use_emulator ? true : null

  # Configure local emulator endpoints only when enabled
  dynamic "endpoints" {
    for_each = var.use_emulator ? [1] : []

    content {
      ec2            = "https://127.0.0.1:9297"
      eks            = "https://127.0.0.1:9297"
      ecr            = "https://127.0.0.1:9297"
      elasticache    = "https://127.0.0.1:9297"
      iam            = "https://127.0.0.1:9297"
      secretsmanager = "https://127.0.0.1:9297"
      sts            = "https://127.0.0.1:9297"
    }
  }
}
