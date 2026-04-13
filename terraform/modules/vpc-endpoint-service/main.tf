resource "aws_vpc_endpoint_service" "this" {
  acceptance_required        = var.acceptance_required
  network_load_balancer_arns = var.network_load_balancer_arns
  gateway_load_balancer_arns = var.gateway_load_balancer_arns

  supported_ip_address_types = var.supported_ip_address_types

  tags = merge(var.tags, {
    Name        = "${var.environment}-${var.service_name}"
    Environment = var.environment
    ManagedBy   = "terraform"
  })

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_vpc_endpoint_service_allowed_principal" "allowed" {
  for_each = toset(var.allowed_principals)

  vpc_endpoint_service_id = aws_vpc_endpoint_service.this.id
  principal_arn           = each.value
}

resource "aws_vpc_endpoint_connection_notification" "rejection" {
  vpc_endpoint_service_id     = aws_vpc_endpoint_service.this.id
  connection_notification_arn = var.sns_topic_arn
  connection_events           = ["Reject", "Accept", "Delete"]
}
