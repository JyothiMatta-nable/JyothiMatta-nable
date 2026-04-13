terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }

  # Uncomment and configure for your remote backend
  # backend "s3" {
  #   bucket         = "your-terraform-state-bucket"
  #   key            = "slr-systems/vpc-endpoint-monitoring/terraform.tfstate"
  #   region         = "us-east-1"
  #   dynamodb_table = "terraform-locks"
  #   encrypt        = true
  # }
}
