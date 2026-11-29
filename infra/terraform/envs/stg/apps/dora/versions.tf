terraform {
  required_version = ">= 1.11"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project     = "procal"
      ManagedBy   = "terraform"
      Owner       = "Ch3-Group1"
      Application = var.application
      Group       = var.group_name
      Environment = var.environment
    }
  }
}
