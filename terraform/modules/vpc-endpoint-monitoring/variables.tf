variable "environment" {
  description = "Environment name (e.g. slr-systems, production)"
  type        = string
}

variable "alert_email_addresses" {
  description = "Email addresses to receive VPC endpoint alerts (NextStage team)"
  type        = list(string)
  default     = []
}

variable "slack_webhook_url" {
  description = "Slack incoming webhook URL for endpoint failure notifications (optional)"
  type        = string
  default     = ""
  sensitive   = true
}

variable "vpc_endpoint_id" {
  description = "Specific VPC endpoint ID to monitor. Use empty string to monitor all endpoints."
  type        = string
  default     = ""
}

variable "endpoint_service_ids" {
  description = "List of VPC endpoint service IDs to create per-service alarms for"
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

variable "tags" {
  description = "Additional tags to apply to all resources"
  type        = map(string)
  default     = {}
}
