output "sns_topic_arn" {
  description = "ARN of the VPC endpoint alerts SNS topic"
  value       = module.vpc_endpoint_monitoring.sns_topic_arn
}

output "rejected_endpoint_alarm_arn" {
  description = "ARN of the rejected endpoint CloudWatch alarm"
  value       = module.vpc_endpoint_monitoring.rejected_endpoint_alarm_arn
}

output "dashboard_arn" {
  description = "ARN of the CloudWatch VPC endpoint health dashboard"
  value       = module.vpc_endpoint_monitoring.dashboard_arn
}

output "endpoint_service_ids" {
  description = "Map of service name to endpoint service ID"
  value       = { for k, v in module.vpc_endpoint_service : k => v.service_id }
}

output "endpoint_service_names" {
  description = "Map of service name to endpoint service name (for consumers)"
  value       = { for k, v in module.vpc_endpoint_service : k => v.service_name }
}
