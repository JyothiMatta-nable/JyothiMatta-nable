variable "name" {
  description = "Name prefix for resources"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID where the security group will be created"
  type        = string
}

variable "subnet_id" {
  description = "Subnet ID for the Windows Docker host"
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type for the Windows Docker host"
  type        = string
  default     = "t3.xlarge"
}

variable "ami_id" {
  description = "AMI ID for the Windows Docker host"
  type        = string
}

variable "key_name" {
  description = "SSH key pair name"
  type        = string
  default     = ""
}

variable "iam_instance_profile" {
  description = "IAM instance profile for the EC2 instance"
  type        = string
  default     = ""
}

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}
