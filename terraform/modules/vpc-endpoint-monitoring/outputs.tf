output "sns_topic_arn" {
  description = "ARN of the SNS topic for VPC endpoint alerts"
  value       = aws_sns_topic.vpc_endpoint_alerts.arn
}

output "rejected_endpoint_alarm_arn" {
  description = "ARN of the CloudWatch alarm for rejected VPC endpoints"
  value       = aws_cloudwatch_metric_alarm.vpc_endpoint_rejected.arn
}

output "endpoint_service_alarm_arns" {
  description = "Map of endpoint service ID to rejected-connection alarm ARN"
  value       = { for k, v in aws_cloudwatch_metric_alarm.endpoint_service_rejected_connections : k => v.arn }
}

output "active_connections_alarm_arns" {
  description = "Map of endpoint service ID to zero-active-connections alarm ARN"
  value       = { for k, v in aws_cloudwatch_metric_alarm.endpoint_active_connections : k => v.arn }
}

output "dashboard_arn" {
  description = "ARN of the CloudWatch dashboard for VPC endpoint health"
  value       = aws_cloudwatch_dashboard.vpc_endpoints.dashboard_arn
}

output "event_rule_arn" {
  description = "ARN of the EventBridge rule for VPC endpoint state changes"
  value       = aws_cloudwatch_event_rule.vpc_endpoint_state_change.arn
}
