# VPC Endpoint Monitoring Module

Terraform module that creates CloudWatch alarms, EventBridge rules, and an SNS notification pipeline to detect and alert on VPC endpoints transitioning to `REJECTED` state.

## Resources Created

- **SNS Topic** with email and optional Slack webhook subscriptions
- **CloudWatch Metric Alarm** for rejected endpoint connections (aggregate)
- **Per-service CloudWatch Alarms** for rejected connections and zero active connections
- **EventBridge Rule** to capture VPC endpoint state changes via CloudTrail
- **CloudWatch Dashboard** showing endpoint health metrics

## Usage

```hcl
module "vpc_endpoint_monitoring" {
  source = "../../modules/vpc-endpoint-monitoring"

  environment           = "slr-systems"
  alert_email_addresses = ["oncall@example.com"]
  endpoint_service_ids  = ["vpce-svc-0123456789abcdef0"]

  tags = {
    Team = "NextStage"
  }
}
```

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| `environment` | Environment name | `string` | — | yes |
| `alert_email_addresses` | Emails for alerts | `list(string)` | `[]` | no |
| `slack_webhook_url` | Slack webhook URL | `string` | `""` | no |
| `vpc_endpoint_id` | Specific endpoint ID to monitor | `string` | `""` | no |
| `endpoint_service_ids` | Service IDs for per-service alarms | `list(string)` | `[]` | no |
| `alarm_evaluation_periods` | Consecutive breach periods | `number` | `1` | no |
| `alarm_threshold` | Rejected count threshold | `number` | `1` | no |
| `alarm_period_seconds` | Metric evaluation period | `number` | `300` | no |
| `zero_connections_evaluation_periods` | Periods before zero-connections alarm | `number` | `3` | no |
| `tags` | Additional tags | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `sns_topic_arn` | ARN of the alerts SNS topic |
| `rejected_endpoint_alarm_arn` | ARN of the rejected endpoint alarm |
| `endpoint_service_alarm_arns` | Map of service ID to rejected alarm ARN |
| `active_connections_alarm_arns` | Map of service ID to active connections alarm ARN |
| `dashboard_arn` | ARN of the CloudWatch dashboard |
| `event_rule_arn` | ARN of the EventBridge rule |
