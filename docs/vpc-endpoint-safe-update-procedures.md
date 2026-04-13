# Safe Update Procedures for VPC Endpoint Services

## Overview

VPC endpoint services are **critical infrastructure** that, if destroyed or misconfigured, cause immediate outages for all consumers connected via PrivateLink. This document describes safe procedures for making changes to endpoint services managed by Terraform in the `slr-systems` environment.

**Key principle:** Endpoint services must never be destroyed and recreated. The service ID is embedded in consumer VPC endpoint configurations across accounts. A new service ID requires all consumers to update their endpoints—causing coordinated outages.

---

## Table of Contents

1. [Terraform Safeguards in Place](#terraform-safeguards-in-place)
2. [Safe Change Procedures](#safe-change-procedures)
3. [Dangerous Operations to Avoid](#dangerous-operations-to-avoid)
4. [Emergency Procedures](#emergency-procedures)
5. [Change Checklist](#change-checklist)

---

## Terraform Safeguards in Place

### prevent_destroy Lifecycle Rule

All VPC endpoint services in `slr-systems` use the `prevent_destroy` lifecycle rule:

```hcl
resource "aws_vpc_endpoint_service" "this" {
  # ...
  lifecycle {
    prevent_destroy = true
  }
}
```

This means:
- `terraform destroy` targeting this resource will **fail with an error**
- `terraform apply` that would replace the resource (destroy + create) will **fail with an error**
- The resource can still be **updated in-place** for safe attribute changes

### Connection Event Notifications

All endpoint services have SNS notifications configured for `Reject`, `Accept`, and `Delete` events. These feed into the CloudWatch monitoring pipeline and alert the NextStage team.

### What prevent_destroy Does NOT Protect Against

- Manual deletion via the AWS Console or CLI
- Removing the resource block from Terraform and running `apply` (Terraform will error, but if you also remove the lifecycle block first, it will succeed)
- State manipulation (`terraform state rm`)
- AWS account-level operations

---

## Safe Change Procedures

### Adding Allowed Principals

**Risk level: Low** — This is an in-place update that does not affect existing connections.

```bash
cd terraform/environments/slr-systems

# 1. Update terraform.tfvars with the new principal
# 2. Plan and verify only the permission resource changes
terraform plan -target='module.vpc_endpoint_service["service-name"].aws_vpc_endpoint_service_allowed_principal'

# 3. Verify the plan output shows only "create" for the new principal
# 4. Apply
terraform apply -target='module.vpc_endpoint_service["service-name"].aws_vpc_endpoint_service_allowed_principal'
```

### Changing Acceptance Mode

**Risk level: Medium** — Changing from `acceptance_required = true` to `false` (or vice versa) is an in-place update. However, changing to `true` means new connections will require manual acceptance.

```bash
# 1. Announce the change to all consumer teams
# 2. Plan
terraform plan

# 3. Verify plan shows "update in-place" NOT "must be replaced"
# 4. Apply during maintenance window
terraform apply
```

### Updating Load Balancer ARNs

**Risk level: High** — Changing NLB associations can trigger a resource replacement depending on the change type.

```bash
# 1. ALWAYS plan first
terraform plan

# 2. If plan shows "must be replaced" — STOP. Do not apply.
#    See "Dangerous Operations" section below.

# 3. If plan shows "update in-place":
#    a. Schedule maintenance window
#    b. Notify consumer teams of potential brief disruption
#    c. Apply
terraform apply
```

### Adding a New Endpoint Service

**Risk level: Low** — New services don't affect existing ones.

```bash
# 1. Add new entry to endpoint_services in terraform.tfvars
# 2. Plan
terraform plan

# 3. Verify plan shows only "create" actions
# 4. Apply
terraform apply

# 5. Share the new service name with consumers:
terraform output endpoint_service_names
```

---

## Dangerous Operations to Avoid

### NEVER: Remove a Service from Terraform Without Planning

Removing an endpoint service block from Terraform configuration will cause `terraform plan` to show a destroy action. The `prevent_destroy` lifecycle rule will block this, but you should never attempt it.

### NEVER: Use terraform state rm on Endpoint Services

Removing the resource from state causes Terraform to lose track of it. The next `apply` will try to create a duplicate, and the original resource becomes unmanaged.

If you must remove from state (e.g., migrating to a different state file):

```bash
# 1. Document the current service ID
terraform state show 'module.vpc_endpoint_service["service-name"].aws_vpc_endpoint_service.this'

# 2. Remove from source state
terraform state rm 'module.vpc_endpoint_service["service-name"].aws_vpc_endpoint_service.this'

# 3. IMMEDIATELY import into destination state
terraform import \
  'module.vpc_endpoint_service["service-name"].aws_vpc_endpoint_service.this' \
  vpce-svc-0123456789abcdef0
```

### NEVER: Use -replace Flag on Endpoint Services

```bash
# DO NOT RUN THIS:
terraform apply -replace='module.vpc_endpoint_service["service-name"].aws_vpc_endpoint_service.this'
```

This bypasses `prevent_destroy` and destroys the service. All consumer connections will be immediately rejected.

### NEVER: Modify Terraform Code to Remove prevent_destroy

If you find yourself wanting to remove the `prevent_destroy` lifecycle rule, **stop and escalate**. There is almost certainly a safer approach.

---

## Emergency Procedures

### If an Endpoint Service Was Accidentally Destroyed

1. **Assess impact:** Identify all consumer accounts and endpoints connected to the destroyed service
2. **Recreate the service immediately:**
   ```bash
   terraform apply
   ```
3. **Note:** The new service will have a **different service ID**
4. **Contact all consumer teams** to update their VPC endpoints with the new service name
5. **Accept pending connections:**
   ```bash
   aws ec2 accept-vpc-endpoint-connections \
     --service-id vpce-svc-NEW_ID \
     --vpc-endpoint-ids vpce-consumer1 vpce-consumer2
   ```
6. **Post-incident:** File a post-mortem, update runbooks

### If Connections Are Being Rejected Unexpectedly

See the [VPC Endpoint Troubleshooting Guide](./vpc-endpoint-troubleshooting.md).

### If Terraform Plan Shows Unexpected Replacement

```bash
# 1. Do NOT apply
# 2. Check what's forcing the replacement
terraform plan -no-color 2>&1 | grep "forces replacement"

# 3. Common causes:
#    - Provider version upgrade changed resource schema
#    - An immutable attribute was modified (e.g., NLB ARN change)
#    - Terraform state corruption

# 4. Solutions:
#    a. Revert the offending configuration change
#    b. Pin the provider version if it's a provider issue
#    c. If state is corrupted, re-import:
terraform import \
  'module.vpc_endpoint_service["service-name"].aws_vpc_endpoint_service.this' \
  vpce-svc-0123456789abcdef0
```

---

## Change Checklist

Use this checklist for any change to VPC endpoint services in `slr-systems`:

- [ ] **Plan reviewed:** `terraform plan` output reviewed, no unexpected destroys or replacements
- [ ] **No "must be replaced" actions** on `aws_vpc_endpoint_service` resources
- [ ] **Consumer teams notified** (if the change affects connectivity)
- [ ] **Maintenance window scheduled** (for medium/high risk changes)
- [ ] **Rollback plan documented** before applying
- [ ] **CloudWatch dashboard checked** after apply to verify healthy state
- [ ] **Connection state verified** after apply:
  ```bash
  aws ec2 describe-vpc-endpoint-connections \
    --filters "Name=service-id,Values=vpce-svc-YOUR_ID" \
    --query 'VpcEndpointConnections[*].{Endpoint:VpcEndpointId,State:VpcEndpointState}' \
    --output table
  ```
- [ ] **Post-change monitoring:** Watch alarms for 30 minutes after apply
