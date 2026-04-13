# VPC Endpoint Service Module

Terraform module that creates a VPC endpoint service with **`prevent_destroy`** lifecycle protection, allowed principal management, and SNS connection event notifications.

## Destroy Protection

This module includes `lifecycle { prevent_destroy = true }` on the endpoint service resource. This prevents accidental destruction via `terraform destroy` or resource replacement. See [Safe Update Procedures](../../../docs/vpc-endpoint-safe-update-procedures.md) before making changes.

## Resources Created

- **VPC Endpoint Service** with destroy protection
- **Allowed Principal** entries for each specified principal ARN
- **Connection Notification** for Reject, Accept, and Delete events

## Usage

```hcl
module "vpc_endpoint_service" {
  source = "../../modules/vpc-endpoint-service"

  environment                = "slr-systems"
  service_name               = "ums-privatelink"
  acceptance_required        = true
  network_load_balancer_arns = ["arn:aws:elasticloadbalancing:..."]
  allowed_principals         = ["arn:aws:iam::123456789012:root"]
  sns_topic_arn              = module.monitoring.sns_topic_arn

  tags = {
    Team = "NextStage"
  }
}
```

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| `environment` | Environment name | `string` | — | yes |
| `service_name` | Logical service name | `string` | — | yes |
| `acceptance_required` | Require manual acceptance | `bool` | `true` | no |
| `network_load_balancer_arns` | NLB ARNs | `list(string)` | `[]` | no |
| `gateway_load_balancer_arns` | GWLB ARNs | `list(string)` | `[]` | no |
| `supported_ip_address_types` | IP types | `list(string)` | `["ipv4"]` | no |
| `allowed_principals` | Principal ARNs allowed to connect | `list(string)` | `[]` | no |
| `sns_topic_arn` | SNS topic for notifications | `string` | — | yes |
| `tags` | Additional tags | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `service_id` | Endpoint service ID |
| `service_name` | Service name for consumers |
| `service_state` | Current service state |
| `availability_zones` | Available AZs |
| `base_endpoint_dns_names` | DNS names |
| `connection_notification_id` | Connection notification ID |
