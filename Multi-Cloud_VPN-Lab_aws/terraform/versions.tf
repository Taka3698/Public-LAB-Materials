terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.40.0"
    }
    random = {
      source  = "hashicorp/random"
      version = ">= 3.5.0"
    }
  }
}

# Credentials come from the AWS CLI configuration (~/.aws/credentials, SSO, or env vars).
# Set aws_profile to use a named profile; leave null for the default chain.
provider "aws" {
  region  = var.region
  profile = var.aws_profile

  default_tags {
    tags = {
      Project   = "Hybrid_Multi-Cloud_VPN-Lab"
      ManagedBy = "terraform"
    }
  }
}
