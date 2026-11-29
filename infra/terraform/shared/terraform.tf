terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.60"
    }
  }
  backend "s3" {}
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project     = "procal"
      Group       = var.group
      ManagedBy   = "terraform"
      Owner       = var.owner
      Application = "procal"
      Environment = "shared"
    }
  }
}
