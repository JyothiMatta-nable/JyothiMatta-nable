provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Environment = "slr-systems"
      Team        = "NextStage"
      ManagedBy   = "terraform"
    }
  }
}
