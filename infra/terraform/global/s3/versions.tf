terraform {
  required_version = ">= 1.11"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # No backend block — stays local intentionally
}

provider "aws" {
  region = var.region
  # Was the ONLY stack with no default_tags — the terraform state buckets were
  # invisible to tag-based cost grouping (2026-07-15 tagging audit).
  default_tags {
    tags = {
      Project     = "procal"
      ManagedBy   = "terraform"
      Owner       = "Ch3-Group1"
      Application = "procal"
      Group       = "g1"
      Environment = "global"
    }
  }
}