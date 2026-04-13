# VPC Endpoint Troubleshooting Guide

## Overview

This document provides procedures for diagnosing and resolving VPC endpoint issues, specifically endpoints that transition to `REJECTED` state. It covers the CloudWatch monitoring setup, common failure scenarios, and step-by-step resolution procedures.

**Related incident:** NS-4703 (UMS-test1 PrivateLink endpoint rejection)

---

## Table of Contents

1. [Understanding Endpoint States](#understanding-endpoint-states)
2. [Alert Response Procedure](#alert-response-procedure)
3. [Common Causes of Rejection](#common-causes-of-rejection)
4. [Diagnosis Steps](#diagnosis-steps)
5. [Resolution Procedures](#resolution-procedures)
6. [Escalation Path](#escalation-path)

---

## Understanding Endpoint States

VPC endpoints transition through these states:

| State | Description | Action Required |
|-------|-------------|-----------------|
| `PendingAcceptance` | Connection requested, awaiting approval | Accept or reject within SLA |
| `Available` | Connection active and healthy | None |
| `Rejected` | Connection explicitly or automatically rejected | **Immediate investigation** |
| `Expired` | Pending connection was not acted on in time | Re-request connection |
| `Deleting` | Endpoint is being removed | Verify intentional |
| `Deleted` | Endpoint has been removed | Verify intentional |
| `Failed` | Endpoint creation failed | Check service permissions |

### Critical: REJECTED State

A `REJECTED` state means traffic from the consumer VPC to the provider service is **completely blocked**. This causes:

- Silent outages for services relying on PrivateLink
- No automatic recovery—manual intervention required
- Potential data flow disruption across accounts

---

## Alert Response Procedure

When you receive a CloudWatch alert for rejected endpoints:

### Step 1: Acknowledge the Alert

- Check the SNS notification or Slack alert in `#nextstage-alerts`
- Note the endpoint service ID and timestamp from the alert body

### Step 2: Identify the Affected Resources

```bash
# List endpoint connections for a specific service
aws ec2 describe-vpc-endpoint-connections \
  --filters "Name=vpc-endpoint-state,Values=rejected" \
  --query 'VpcEndpointConnections[*].{ServiceId:ServiceId,EndpointId:VpcEndpointId,State:VpcEndpointState,Owner:VpcEndpointOwner}' \
  --output table

# Get details of a specific endpoint
aws ec2 describe-vpc-endpoints \
  --vpc-endpoint-ids vpce-0123456789abcdef0 \
  --query 'VpcEndpoints[*].{Id:VpcEndpointId,State:State,ServiceName:ServiceName,CreationTimestamp:CreationTimestamp}' \
  --output table
```

### Step 3: Check CloudTrail for the Rejection Event

```bash
# Search CloudTrail for rejection events in the last 24 hours
aws cloudtrail lookup-events \
  --lookup-attributes AttributeKey=EventName,AttributeValue=RejectVpcEndpointConnections \
  --start-time $(date -u -d '24 hours ago' +%Y-%m-%dT%H:%M:%SZ) \
  --query 'Events[*].{Time:EventTime,User:Username,Event:CloudTrailEvent}' \
  --output table
```

### Step 4: Resolve (see Resolution Procedures below)

### Step 5: Verify Recovery

```bash
# Confirm the endpoint is back in Available state
aws ec2 describe-vpc-endpoints \
  --vpc-endpoint-ids vpce-0123456789abcdef0 \
  --query 'VpcEndpoints[0].State'
```

---

## Common Causes of Rejection

### 1. Principal Not in Allowed List

The most common cause. The consumer account or IAM principal is not listed in the endpoint service's allowed principals.

**Symptoms:**
- New endpoint connection goes directly to `Rejected`
- CloudTrail shows no manual rejection event

**Check:**
```bash
aws ec2 describe-vpc-endpoint-service-permissions \
  --service-id vpce-svc-0123456789abcdef0 \
  --query 'AllowedPrincipals[*].Principal'
```

### 2. Manual Rejection via Console or API

Someone explicitly rejected the connection.

**Symptoms:**
- Endpoint was previously in `PendingAcceptance` or `Available`
- CloudTrail shows `RejectVpcEndpointConnections` event with a user identity

**Check:**
```bash
aws cloudtrail lookup-events \
  --lookup-attributes AttributeKey=EventName,AttributeValue=RejectVpcEndpointConnections \
  --max-results 10
```

### 3. Terraform Destroy or Replace Operation

A `terraform destroy` or resource replacement recreated the endpoint service with a new ID, invalidating existing connections.

**Symptoms:**
- Multiple endpoints rejected simultaneously
- Endpoint service ID changed
- Terraform state shows the resource was replaced

**Check:**
```bash
# In the Terraform working directory
terraform state show 'module.vpc_endpoint_service["your-service"].aws_vpc_endpoint_service.this'
```

### 4. Service Quota or Limit Hit

The endpoint service has reached its connection limit.

**Check:**
```bash
aws ec2 describe-vpc-endpoint-connections \
  --filters "Name=service-id,Values=vpce-svc-0123456789abcdef0" \
  --query 'length(VpcEndpointConnections[?VpcEndpointState==`available`])'
```

### 5. Cross-Region or Cross-AZ Mismatch

Consumer endpoint is in a different AZ than the provider service's load balancer subnets.

---

## Diagnosis Steps

### Full Diagnostic Script

```bash
#!/bin/bash
# vpc-endpoint-diagnose.sh — Run from the provider account

SERVICE_ID="${1:?Usage: $0 <service-id>}"

echo "=== Endpoint Service Details ==="
aws ec2 describe-vpc-endpoint-service-configurations \
  --service-ids "$SERVICE_ID" \
  --output table

echo ""
echo "=== Allowed Principals ==="
aws ec2 describe-vpc-endpoint-service-permissions \
  --service-id "$SERVICE_ID" \
  --output table

echo ""
echo "=== Current Connections ==="
aws ec2 describe-vpc-endpoint-connections \
  --filters "Name=service-id,Values=$SERVICE_ID" \
  --output table

echo ""
echo "=== Rejected Connections (last 7 days) ==="
aws cloudtrail lookup-events \
  --lookup-attributes AttributeKey=ResourceType,AttributeValue=AWS::EC2::VpcEndpointService \
  --start-time "$(date -u -d '7 days ago' +%Y-%m-%dT%H:%M:%SZ)" \
  --query "Events[?contains(CloudTrailEvent, '$SERVICE_ID')].[EventTime,EventName,Username]" \
  --output table

echo ""
echo "=== CloudWatch Alarm State ==="
aws cloudwatch describe-alarms \
  --alarm-name-prefix "slr-systems-endpoint-svc" \
  --query 'MetricAlarms[*].{Name:AlarmName,State:StateValue,Reason:StateReason}' \
  --output table
```

---

## Resolution Procedures

### Re-accept a Rejected Connection

If a connection was incorrectly rejected:

```bash
# The consumer must delete the rejected endpoint and create a new one.
# On the provider side, ensure the principal is in the allowed list:

aws ec2 modify-vpc-endpoint-service-permissions \
  --service-id vpce-svc-0123456789abcdef0 \
  --add-allowed-principals "arn:aws:iam::CONSUMER_ACCOUNT_ID:root"

# Then the consumer re-creates the endpoint:
# (Run in consumer account)
aws ec2 create-vpc-endpoint \
  --vpc-id vpc-consumer123 \
  --service-name com.amazonaws.vpce.us-east-1.vpce-svc-0123456789abcdef0 \
  --vpc-endpoint-type Interface \
  --subnet-ids subnet-abc123

# Accept the new connection on the provider side:
aws ec2 accept-vpc-endpoint-connections \
  --service-id vpce-svc-0123456789abcdef0 \
  --vpc-endpoint-ids vpce-new-endpoint-id
```

### Restore After Terraform Destroy

If `prevent_destroy` was bypassed and the service was destroyed:

1. **Do NOT run `terraform apply` immediately** — this creates a new service ID
2. Import the existing service if it still exists:
   ```bash
   terraform import \
     'module.vpc_endpoint_service["your-service"].aws_vpc_endpoint_service.this' \
     vpce-svc-existing-id
   ```
3. If the service was already destroyed, see [Safe Update Procedures](./vpc-endpoint-safe-update-procedures.md)

### Add a Missing Allowed Principal

```bash
# Via AWS CLI
aws ec2 modify-vpc-endpoint-service-permissions \
  --service-id vpce-svc-0123456789abcdef0 \
  --add-allowed-principals "arn:aws:iam::ACCOUNT_ID:root"

# Via Terraform — add to the endpoint_services variable in terraform.tfvars:
# endpoint_services = {
#   "ums-privatelink" = {
#     ...
#     allowed_principals = [
#       "arn:aws:iam::EXISTING_ACCOUNT:root",
#       "arn:aws:iam::NEW_ACCOUNT:root"    # <-- add new principal
#     ]
#   }
# }
# Then: terraform plan && terraform apply
```

---

## Escalation Path

| Severity | Condition | Action |
|----------|-----------|--------|
| **P1** | Production PrivateLink outage, services unreachable | Page NextStage on-call, engage AWS Support (Business/Enterprise) |
| **P2** | Non-production endpoint rejected, or production endpoint degraded | Notify NextStage in Slack `#nextstage-alerts`, resolve within 4 hours |
| **P3** | Monitoring gap detected, alarm not firing | Create ticket, fix in next sprint |

### Contacts

| Role | Contact |
|------|---------|
| NextStage On-Call | See PagerDuty schedule |
| AWS Account Team | File support case via AWS Console |
| Platform Engineering | Slack `#platform-eng` |
