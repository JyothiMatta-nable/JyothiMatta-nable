locals {
  environment = "slr-systems"

  common_tags = {
    Environment = local.environment
    Team        = "NextStage"
    ManagedBy   = "terraform"
    Repository  = "JyothiMatta-nable/JyothiMatta-nable"
  }
}

module "vpc_endpoint_monitoring" {
  source = "../../modules/vpc-endpoint-monitoring"

  environment           = local.environment
  alert_email_addresses = var.alert_email_addresses
  slack_webhook_url     = var.slack_webhook_url
  endpoint_service_ids  = var.endpoint_service_ids

  alarm_evaluation_periods            = var.alarm_evaluation_periods
  alarm_threshold                     = var.alarm_threshold
  alarm_period_seconds                = var.alarm_period_seconds
  zero_connections_evaluation_periods = var.zero_connections_evaluation_periods

  tags = local.common_tags
}

module "vpc_endpoint_service" {
  source   = "../../modules/vpc-endpoint-service"
  for_each = var.endpoint_services

  environment                = local.environment
  service_name               = each.key
  acceptance_required        = each.value.acceptance_required
  network_load_balancer_arns = each.value.network_load_balancer_arns
  gateway_load_balancer_arns = lookup(each.value, "gateway_load_balancer_arns", [])
  allowed_principals         = each.value.allowed_principals
  sns_topic_arn              = module.vpc_endpoint_monitoring.sns_topic_arn

  tags = local.common_tags
}
