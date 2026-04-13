output "service_id" {
  description = "ID of the VPC endpoint service"
  value       = aws_vpc_endpoint_service.this.id
}

output "service_name" {
  description = "Service name of the VPC endpoint service (for consumers to connect)"
  value       = aws_vpc_endpoint_service.this.service_name
}

output "service_state" {
  description = "State of the VPC endpoint service"
  value       = aws_vpc_endpoint_service.this.state
}

output "availability_zones" {
  description = "Availability zones in which the service is available"
  value       = aws_vpc_endpoint_service.this.availability_zones
}

output "base_endpoint_dns_names" {
  description = "DNS names for the endpoint service"
  value       = aws_vpc_endpoint_service.this.base_endpoint_dns_names
}

output "connection_notification_id" {
  description = "ID of the connection notification"
  value       = aws_vpc_endpoint_connection_notification.rejection.id
}
