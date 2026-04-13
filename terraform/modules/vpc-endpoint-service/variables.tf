variable "environment" {
  description = "Environment name (e.g. slr-systems, production)"
  type        = string
}

variable "service_name" {
  description = "Logical name for the endpoint service (used in resource naming)"
  type        = string
}

variable "acceptance_required" {
  description = "Whether VPC endpoint connection requests require manual acceptance"
  type        = bool
  default     = true
}

variable "network_load_balancer_arns" {
  description = "ARNs of the Network Load Balancers backing the endpoint service"
  type        = list(string)
  default     = []
}

variable "gateway_load_balancer_arns" {
  description = "ARNs of the Gateway Load Balancers backing the endpoint service"
  type        = list(string)
  default     = []
}

variable "supported_ip_address_types" {
  description = "IP address types supported by the endpoint service"
  type        = list(string)
  default     = ["ipv4"]
}

variable "allowed_principals" {
  description = "List of ARNs of principals allowed to connect to the endpoint service"
  type        = list(string)
  default     = []
}

variable "sns_topic_arn" {
  description = "ARN of the SNS topic for connection event notifications"
  type        = string
}

variable "tags" {
  description = "Additional tags to apply to all resources"
  type        = map(string)
  default     = {}
}
