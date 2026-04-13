resource "aws_sns_topic" "vpc_endpoint_alerts" {
  name = "${var.environment}-vpc-endpoint-alerts"

  tags = merge(var.tags, {
    Name        = "${var.environment}-vpc-endpoint-alerts"
    Environment = var.environment
    ManagedBy   = "terraform"
  })
}

resource "aws_sns_topic_subscription" "email" {
  for_each = toset(var.alert_email_addresses)

  topic_arn = aws_sns_topic.vpc_endpoint_alerts.arn
  protocol  = "email"
  endpoint  = each.value
}

resource "aws_sns_topic_subscription" "slack_webhook" {
  count = var.slack_webhook_url != "" ? 1 : 0

  topic_arn = aws_sns_topic.vpc_endpoint_alerts.arn
  protocol  = "https"
  endpoint  = var.slack_webhook_url
}

resource "aws_sns_topic_policy" "vpc_endpoint_alerts" {
  arn = aws_sns_topic.vpc_endpoint_alerts.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowCloudWatchAlarms"
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action    = "SNS:Publish"
        Resource  = aws_sns_topic.vpc_endpoint_alerts.arn
        Condition = {
          ArnLike = {
            "aws:SourceArn" = "arn:aws:cloudwatch:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:alarm:*"
          }
        }
      },
      {
        Sid       = "AllowEventBridge"
        Effect    = "Allow"
        Principal = { Service = "events.amazonaws.com" }
        Action    = "SNS:Publish"
        Resource  = aws_sns_topic.vpc_endpoint_alerts.arn
      }
    ]
  })
}

resource "aws_cloudwatch_event_rule" "vpc_endpoint_state_change" {
  name        = "${var.environment}-vpc-endpoint-state-change"
  description = "Detects VPC endpoint state transitions including REJECTED state"

  event_pattern = jsonencode({
    source      = ["aws.ec2"]
    detail-type = ["AWS API Call via CloudTrail"]
    detail = {
      eventSource = ["ec2.amazonaws.com"]
      eventName = [
        "ModifyVpcEndpoint",
        "AcceptVpcEndpointConnections",
        "RejectVpcEndpointConnections"
      ]
    }
  })

  tags = merge(var.tags, {
    Name        = "${var.environment}-vpc-endpoint-state-change"
    Environment = var.environment
    ManagedBy   = "terraform"
  })
}

resource "aws_cloudwatch_event_target" "vpc_endpoint_state_sns" {
  rule      = aws_cloudwatch_event_rule.vpc_endpoint_state_change.name
  target_id = "send-to-sns"
  arn       = aws_sns_topic.vpc_endpoint_alerts.arn

  input_transformer {
    input_paths = {
      eventName = "$.detail.eventName"
      region    = "$.region"
      account   = "$.account"
      time      = "$.time"
    }
    input_template = <<-EOF
      "VPC Endpoint State Change Detected in ${var.environment}. Event: <eventName>, Region: <region>, Account: <account>, Time: <time>. Check endpoint status immediately."
    EOF
  }
}

resource "aws_cloudwatch_metric_alarm" "vpc_endpoint_rejected" {
  alarm_name          = "${var.environment}-vpc-endpoint-rejected"
  alarm_description   = "Alert when VPC endpoint connections are rejected. This may indicate PrivateLink configuration issues causing service outages. Ref: NS-4703"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = var.alarm_evaluation_periods
  threshold           = var.alarm_threshold
  treat_missing_data  = "notBreaching"

  metric_query {
    id          = "rejected_connections"
    return_data = true

    metric {
      metric_name = "RejectedConnectionCount"
      namespace   = "AWS/PrivateLinkEndpoints"
      period      = var.alarm_period_seconds
      stat        = "Sum"

      dimensions = {
        VpcEndpointId = var.vpc_endpoint_id != "" ? var.vpc_endpoint_id : "*"
      }
    }
  }

  alarm_actions             = [aws_sns_topic.vpc_endpoint_alerts.arn]
  ok_actions                = [aws_sns_topic.vpc_endpoint_alerts.arn]
  insufficient_data_actions = [aws_sns_topic.vpc_endpoint_alerts.arn]

  tags = merge(var.tags, {
    Name        = "${var.environment}-vpc-endpoint-rejected"
    Environment = var.environment
    ManagedBy   = "terraform"
    Reference   = "NS-4703"
  })
}

resource "aws_cloudwatch_metric_alarm" "endpoint_service_rejected_connections" {
  for_each = toset(var.endpoint_service_ids)

  alarm_name          = "${var.environment}-endpoint-svc-rejected-${each.value}"
  alarm_description   = "Alert when endpoint service ${each.value} rejects connections. Check PrivateLink allowed principals and service permissions."
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = var.alarm_evaluation_periods
  threshold           = var.alarm_threshold
  treat_missing_data  = "notBreaching"

  metric_query {
    id          = "rejected"
    return_data = true

    metric {
      metric_name = "RejectedConnectionCount"
      namespace   = "AWS/PrivateLinkServices"
      period      = var.alarm_period_seconds
      stat        = "Sum"

      dimensions = {
        ServiceId = each.value
      }
    }
  }

  alarm_actions             = [aws_sns_topic.vpc_endpoint_alerts.arn]
  ok_actions                = [aws_sns_topic.vpc_endpoint_alerts.arn]
  insufficient_data_actions = [aws_sns_topic.vpc_endpoint_alerts.arn]

  tags = merge(var.tags, {
    Name        = "${var.environment}-endpoint-svc-rejected-${each.value}"
    Environment = var.environment
    ManagedBy   = "terraform"
  })
}

resource "aws_cloudwatch_metric_alarm" "endpoint_active_connections" {
  for_each = toset(var.endpoint_service_ids)

  alarm_name          = "${var.environment}-endpoint-svc-no-active-${each.value}"
  alarm_description   = "Alert when endpoint service ${each.value} has zero active connections. This may indicate a connectivity loss."
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = var.zero_connections_evaluation_periods
  threshold           = 1
  treat_missing_data  = "breaching"

  metric_query {
    id          = "active"
    return_data = true

    metric {
      metric_name = "ActiveConnectionCount"
      namespace   = "AWS/PrivateLinkServices"
      period      = var.alarm_period_seconds
      stat        = "Average"

      dimensions = {
        ServiceId = each.value
      }
    }
  }

  alarm_actions = [aws_sns_topic.vpc_endpoint_alerts.arn]
  ok_actions    = [aws_sns_topic.vpc_endpoint_alerts.arn]

  tags = merge(var.tags, {
    Name        = "${var.environment}-endpoint-svc-no-active-${each.value}"
    Environment = var.environment
    ManagedBy   = "terraform"
  })
}

resource "aws_cloudwatch_dashboard" "vpc_endpoints" {
  dashboard_name = "${var.environment}-vpc-endpoint-health"

  dashboard_body = jsonencode({
    widgets = concat(
      [
        {
          type   = "text"
          x      = 0
          y      = 0
          width  = 24
          height = 1
          properties = {
            markdown = "# VPC Endpoint Health — ${var.environment}"
          }
        }
      ],
      [for idx, svc_id in var.endpoint_service_ids : {
        type   = "metric"
        x      = 0
        y      = 1 + (idx * 6)
        width  = 12
        height = 6
        properties = {
          metrics = [
            ["AWS/PrivateLinkServices", "ActiveConnectionCount", "ServiceId", svc_id],
            [".", "RejectedConnectionCount", ".", "."],
            [".", "NewConnectionCount", ".", "."]
          ]
          view    = "timeSeries"
          stacked = false
          region  = data.aws_region.current.name
          title   = "Endpoint Service ${svc_id} — Connections"
          period  = 300
        }
      }],
      [for idx, svc_id in var.endpoint_service_ids : {
        type   = "alarm"
        x      = 12
        y      = 1 + (idx * 6)
        width  = 12
        height = 6
        properties = {
          alarms = [
            aws_cloudwatch_metric_alarm.endpoint_service_rejected_connections[svc_id].arn,
            aws_cloudwatch_metric_alarm.endpoint_active_connections[svc_id].arn
          ]
          title = "Alarms — ${svc_id}"
        }
      }]
    )
  })
}

data "aws_region" "current" {}
data "aws_caller_identity" "current" {}
