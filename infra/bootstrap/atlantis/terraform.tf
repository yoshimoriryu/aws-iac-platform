terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.60"
    }
    http = {
      source  = "hashicorp/http"
      version = "~> 3.0"
    }
    gitlab = {
      source  = "gitlabhq/gitlab"
      version = "~> 17.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
  backend "s3" {}
}

# Token via GITLAB_TOKEN env var (api scope on procal-g1); applied locally.
provider "gitlab" {}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project     = "procal"
      Group       = var.group
      ManagedBy   = "terraform"
      Owner       = var.owner
      Application = "procal"
      Environment = "bootstrap"
    }
  }
}
