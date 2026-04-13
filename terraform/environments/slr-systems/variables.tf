variable "aws_region" {
  description = "AWS region for slr-systems environment"
  type        = string
  default     = "us-east-1"
}

variable "alert_email_addresses" {
  description = "NextStage team email addresses for VPC endpoint alerts"
  type        = list(string)
}

variable "slack_webhook_url" {
  description = "Slack webhook URL for NextStage channel notifications"
  type        = string
  default     = ""
  sensitive   = true
}

variable "endpoint_service_ids" {
  description = "Existing VPC endpoint service IDs to monitor"
  type        = list(string)
  default     = []
}

variable "alarm_evaluation_periods" {
  description = "Number of consecutive periods the metric must breach the threshold"
  type        = number
  default     = 1
}

variable "alarm_threshold" {
  description = "Number of rejected connections that triggers the alarm"
  type        = number
  default     = 1
}

variable "alarm_period_seconds" {
  description = "Period in seconds over which the metric is evaluated"
  type        = number
  default     = 300
}

variable "zero_connections_evaluation_periods" {
  description = "Number of periods with zero active connections before alarming"
  type        = number
  default     = 3
}

variable "endpoint_services" {
  description = "Map of VPC endpoint services to create with prevent_destroy lifecycle protection"
  type = map(object({
    acceptance_required        = bool
    network_load_balancer_arns = list(string)
    gateway_load_balancer_arns = optional(list(string), [])
    allowed_principals         = list(string)
  }))
  default = {}
}
