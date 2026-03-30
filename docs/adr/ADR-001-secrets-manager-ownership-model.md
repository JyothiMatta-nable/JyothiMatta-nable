# ADR-001: Secrets Manager Ownership Model — Centralized vs. Team-Owned

| Field           | Value                                                        |
|-----------------|--------------------------------------------------------------|
| **Status**      | Proposed                                                     |
| **Date**        | 2026-03-30                                                   |
| **Ticket**      | NS-2267                                                      |
| **Deciders**    | NorthStar Platform Team                                      |
| **Decision**    | **Option A — Centralized Secrets Manager (Per Environment)** |

---

## 1. Context

NorthStar namespaces need access to secrets stored in AWS Secrets Manager. Secrets
are consumed in two primary contexts:

1. **Kubernetes pods** running in NorthStar namespaces (via External Secrets
   Operator, init containers, or sidecar injection).
2. **Jenkins CI/CD pipelines** that build and deploy workloads into those
   namespaces (via the AWS Secrets Manager Credentials Provider plugin and the
   AWS Secrets Manager SecretSource plugin for Configuration as Code).

Before implementing the integration we must answer a fundamental question: **where
do secrets live and who owns them?**

### Security Requirements (Non-Negotiable)

| # | Requirement              | Description                                                                                        |
|---|--------------------------|----------------------------------------------------------------------------------------------------|
| S1 | Least Privilege         | A pod or pipeline MUST NOT be able to access a secret unless it is explicitly granted access.      |
| S2 | Namespace Isolation     | Secrets for `build-ns-test-dev` MUST NOT be accessible from `build-ns-test-prd`.                  |
| S3 | Environment Isolation   | Strict `dev` / `stg` / `prd` separation MUST be enforced regardless of the ownership model.       |

---

## 2. Options Evaluated

### Option A: Centralized Secrets Manager (Per Environment Account)

A single AWS Secrets Manager instance per environment account (e.g.,
`northstar-dev`, `northstar-stg`, `northstar-prd`). All teams store their
secrets in the environment account that corresponds to the target deployment.

**How isolation works:**

- **Environment isolation** is achieved by AWS account boundaries. The `dev`
  account's Secrets Manager is physically separate from `stg` and `prd`.
- **Namespace isolation** is achieved through a hierarchical naming convention
  and scoped IAM policies (see Section 4).

### Option B: Team-Owned Secrets (Per Team AWS Account)

Each team operates its own AWS Secrets Manager inside its own AWS account. The
NorthStar platform in each environment account accesses team secrets via
cross-account IAM roles and resource-based policies.

**How isolation works:**

- **Environment isolation** requires teams to maintain per-environment accounts
  *or* rely on naming/tagging inside a single account (weaker).
- **Namespace isolation** is naturally provided by the account boundary, but
  cross-account plumbing must be set up for every team-secret pair.

---

## 3. Evaluation Matrix

| Criterion                            | Option A — Centralized                  | Option B — Team-Owned                  |
|--------------------------------------|-----------------------------------------|----------------------------------------|
| **Environment isolation (S3)**       | Inherent — one SM per env account       | Requires per-env team accounts or convention-based separation within a single team account |
| **Namespace isolation (S2)**         | IAM + hierarchical naming (`{ns}/{secret}`) | Account boundary provides strong isolation, but cross-account wiring per namespace is complex |
| **Least privilege (S1)**             | IAM policy scoped to namespace prefix   | IAM role per team; harder to scope within team account |
| **Blast radius of misconfiguration** | Larger within one account (mitigated by strict IAM) | Smaller per team, but misconfigured resource-based policy can expose secrets cross-account |
| **Operational overhead**             | Low — single SM per env; platform team manages IAM templates | High — cross-account roles, customer-managed KMS keys, resource policies per team |
| **KMS key management**               | AWS-managed key (`aws/secretsmanager`) is sufficient | Cross-account access **requires** customer-managed KMS keys per AWS documentation |
| **Jenkins integration complexity**   | Simple — one Credentials Provider config per env pointing at the local account SM | Complex — multiple cross-account credential configurations or assume-role chaining |
| **Jenkins CasC (SecretSource)**      | Direct — `${secret-name}` resolves in the same account | Requires custom SecretSource config per team account or proxy role |
| **Jenkins folder-scoping (PR #348)** | Direct fit — `jenkins:credentials:folder` tag maps to NorthStar namespace folders | Folder scoping helps within Jenkins but does not solve cross-account retrieval |
| **Secret discoverability / audit**   | Central CloudTrail + SM console per env | Distributed across team accounts; requires aggregated logging |
| **Scalability**                      | AWS supports up to 500,000 secrets per account; unlikely to hit limit | No account-level limit concern per team, but operational scale grows linearly with team count |
| **Self-service onboarding**          | Platform provides Terraform modules; teams create secrets under their namespace prefix | Teams must set up SM, KMS, resource policies, and cross-account roles independently |
| **Cost**                             | Single account billing; straightforward | Per-team billing; additional KMS key costs ($1/key/month + API calls) |

---

## 4. Decision

**We select Option A — Centralized Secrets Manager (Per Environment Account).**

### Rationale

1. **Environment isolation is inherent.** Each environment account (`dev`,
   `stg`, `prd`) has its own Secrets Manager. No additional mechanism is needed
   to enforce S3.

2. **Namespace isolation is achievable with a proven pattern.** AWS Prescriptive
   Guidance recommends a hierarchical naming convention for secrets (e.g.,
   `northstar/{namespace}/{secret-name}`). IAM policies with wildcard resource
   ARNs enforce namespace boundaries without cross-account complexity.

3. **Jenkins plugin ecosystem is a natural fit.** The AWS Secrets Manager
   Credentials Provider plugin reads secrets from the *local* account's Secrets
   Manager. Combined with the SecretSource plugin for CasC, secrets can be
   interpolated directly in Jenkins configuration YAML. The in-progress
   folder-scoping feature (PR #348) will allow credentials to be scoped to
   Jenkins folders that map 1:1 with NorthStar namespaces, reinforcing least
   privilege inside Jenkins.

4. **Operational simplicity.** The centralized model avoids the N-teams ×
   M-environments matrix of cross-account roles, KMS keys, and resource-based
   policies that Option B demands.

5. **AWS-managed KMS keys are sufficient.** Cross-account access mandates
   customer-managed KMS keys. By keeping secrets and consumers in the same
   account, we can use the free `aws/secretsmanager` managed key.

### Trade-offs Accepted

- The blast radius within a single environment account is broader than per-team
  accounts. This is mitigated by strict IAM policies bound to namespace prefixes
  and by the immutability of the centralized IAM policy templates (managed by
  the platform team, not individual teams).

---

## 5. IAM Model

### 5.1 Secret Naming Convention

All secrets follow the pattern:

```
northstar/<namespace>/<secret-name>
```

Examples:

```
northstar/build-ns-test-dev/db-password
northstar/build-ns-test-dev/api-key
northstar/payments-prd/stripe-secret
```

### 5.2 IAM Roles

#### 5.2.1 Namespace Workload Role (Pods / Service Accounts)

Each NorthStar namespace receives a dedicated IAM role assumed via IRSA (IAM
Roles for Service Accounts) or EKS Pod Identity.

**Role name pattern:** `northstar-ns-{namespace}-secrets-ro`

**Trust policy** (allows only the specific Kubernetes service account):

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::{ACCOUNT_ID}:oidc-provider/{OIDC_PROVIDER}"
      },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "{OIDC_PROVIDER}:sub": "system:serviceaccount:{namespace}:secrets-reader",
          "{OIDC_PROVIDER}:aud": "sts.amazonaws.com"
        }
      }
    }
  ]
}
```

**Permissions policy** (scoped to the namespace prefix):

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AllowGetSecretsForNamespace",
      "Effect": "Allow",
      "Action": [
        "secretsmanager:GetSecretValue",
        "secretsmanager:DescribeSecret"
      ],
      "Resource": "arn:aws:secretsmanager:{REGION}:{ACCOUNT_ID}:secret:northstar/{namespace}/*"
    },
    {
      "Sid": "DenyAllOtherSecrets",
      "Effect": "Deny",
      "NotResource": "arn:aws:secretsmanager:{REGION}:{ACCOUNT_ID}:secret:northstar/{namespace}/*"
    }
  ]
}
```

#### 5.2.2 Jenkins Pipeline Role

Jenkins pipelines assume a role scoped to the target namespace.

**Role name pattern:** `northstar-jenkins-{namespace}-secrets`

**Trust policy** (allows the Jenkins controller/agent role to assume):

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "AWS": "arn:aws:iam::{ACCOUNT_ID}:role/northstar-jenkins-controller"
      },
      "Action": "sts:AssumeRole",
      "Condition": {
        "StringEquals": {
          "sts:ExternalId": "northstar-jenkins"
        }
      }
    }
  ]
}
```

**Permissions policy** (identical structure to workload role):

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AllowGetSecretsForNamespace",
      "Effect": "Allow",
      "Action": [
        "secretsmanager:GetSecretValue",
        "secretsmanager:DescribeSecret"
      ],
      "Resource": "arn:aws:secretsmanager:{REGION}:{ACCOUNT_ID}:secret:northstar/{namespace}/*"
    }
  ]
}
```

#### 5.2.3 Jenkins Credentials Provider Role (ListSecrets)

The Credentials Provider plugin requires `secretsmanager:ListSecrets` to
discover secrets. This is a global action (cannot be resource-scoped). A
dedicated role with narrow trust limits which principal can list.

**Role name pattern:** `northstar-jenkins-sm-list`

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AllowListSecrets",
      "Effect": "Allow",
      "Action": "secretsmanager:ListSecrets",
      "Resource": "*"
    }
  ]
}
```

> **Note:** `ListSecrets` does not expose secret values, only metadata. Actual
> retrieval is gated by the namespace-scoped roles above.

#### 5.2.4 Platform Admin Role

The NorthStar platform team manages secret lifecycle (create, update, delete,
rotate). This role is restricted to platform team members via SSO/identity
provider group mapping.

**Role name pattern:** `northstar-platform-secrets-admin`

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "FullSecretsManagerAdmin",
      "Effect": "Allow",
      "Action": [
        "secretsmanager:CreateSecret",
        "secretsmanager:UpdateSecret",
        "secretsmanager:DeleteSecret",
        "secretsmanager:PutSecretValue",
        "secretsmanager:GetSecretValue",
        "secretsmanager:DescribeSecret",
        "secretsmanager:ListSecrets",
        "secretsmanager:TagResource",
        "secretsmanager:UntagResource",
        "secretsmanager:RestoreSecret",
        "secretsmanager:RotateSecret",
        "secretsmanager:PutResourcePolicy",
        "secretsmanager:GetResourcePolicy",
        "secretsmanager:DeleteResourcePolicy"
      ],
      "Resource": "arn:aws:secretsmanager:{REGION}:{ACCOUNT_ID}:secret:northstar/*"
    }
  ]
}
```

### 5.3 Required Secret Tags

Every secret MUST carry the following tags:

| Tag Key                          | Example Value             | Purpose                                          |
|----------------------------------|---------------------------|--------------------------------------------------|
| `northstar:namespace`            | `build-ns-test-dev`       | Identifies the owning namespace                  |
| `northstar:environment`          | `dev`                     | Redundant safety label matching the account env  |
| `jenkins:credentials:type`       | `string`                  | Required by the Jenkins Credentials Provider     |
| `jenkins:credentials:folder`     | `build-ns-test-dev`       | Folder-scoping for Jenkins (when PR #348 merges) |

---

## 6. Namespace and Environment Isolation Strategy

### 6.1 Environment Isolation

```
┌───────────────────────┐  ┌───────────────────────┐  ┌───────────────────────┐
│   AWS Account: DEV    │  │   AWS Account: STG    │  │   AWS Account: PRD    │
│                       │  │                       │  │                       │
│  Secrets Manager      │  │  Secrets Manager      │  │  Secrets Manager      │
│  ┌─────────────────┐  │  │  ┌─────────────────┐  │  │  ┌─────────────────┐  │
│  │ northstar/      │  │  │  │ northstar/      │  │  │  │ northstar/      │  │
│  │   ns-a-dev/...  │  │  │  │   ns-a-stg/...  │  │  │  │   ns-a-prd/...  │  │
│  │   ns-b-dev/...  │  │  │  │   ns-b-stg/...  │  │  │  │   ns-b-prd/...  │  │
│  └─────────────────┘  │  │  └─────────────────┘  │  │  └─────────────────┘  │
│                       │  │                       │  │                       │
│  EKS Cluster (dev)    │  │  EKS Cluster (stg)    │  │  EKS Cluster (prd)    │
│  Jenkins (dev)        │  │  Jenkins (stg)        │  │  Jenkins (prd)        │
└───────────────────────┘  └───────────────────────┘  └───────────────────────┘
```

**Enforcement mechanisms:**

1. **Account boundary** — Each environment is a separate AWS account. IAM roles
   in `dev` have zero trust relationship with the `prd` account's Secrets
   Manager.
2. **No cross-account policies** — Since consumers and secrets are co-located in
   the same account, no resource-based policies granting cross-account access
   are created.
3. **SCP guardrails (recommended)** — An AWS Organizations Service Control
   Policy can explicitly deny `secretsmanager:*` actions against ARNs in other
   environment accounts, acting as a safety net against misconfiguration.

### 6.2 Namespace Isolation

```
AWS Account: DEV
└── Secrets Manager
    └── northstar/
        ├── build-ns-test-dev/          ← Only accessible by ns role for build-ns-test-dev
        │   ├── db-password
        │   ├── api-key
        │   └── tls-cert
        ├── payments-dev/               ← Only accessible by ns role for payments-dev
        │   ├── stripe-key
        │   └── db-password
        └── platform-dev/              ← Only accessible by ns role for platform-dev
            └── monitoring-token
```

**Enforcement mechanisms:**

1. **IAM resource ARN wildcards** — Each namespace workload role's policy is
   scoped to `arn:aws:secretsmanager:{REGION}:{ACCOUNT}:secret:northstar/{namespace}/*`.
   A pod in `build-ns-test-dev` cannot call `GetSecretValue` on
   `northstar/payments-dev/stripe-key` because its role does not grant access to
   that resource ARN.

2. **Explicit deny** — Workload roles include a `Deny` statement on
   `NotResource` matching their namespace prefix. Even if a permissive policy is
   accidentally attached elsewhere, the explicit deny takes precedence.

3. **Jenkins folder-scoping** — The `jenkins:credentials:folder` tag on each
   secret restricts credential visibility in Jenkins to the folder matching the
   NorthStar namespace. This provides defense-in-depth inside Jenkins itself, so
   even if IAM is overly broad, Jenkins will not present the credential to
   pipelines outside the designated folder.

4. **Tag-based validation at creation time** — The platform's Terraform modules
   enforce that the `northstar:namespace` tag matches the secret name prefix.
   Secrets that do not conform are rejected during `terraform plan`.

### 6.3 End-to-End Access Flow

#### Pod Accessing a Secret

```
Pod (namespace: build-ns-test-dev)
  │
  ├── Service Account: secrets-reader
  │     └── Annotation: eks.amazonaws.com/role-arn =
  │           arn:aws:iam::DEV_ACCOUNT:role/northstar-ns-build-ns-test-dev-secrets-ro
  │
  ├── IRSA / Pod Identity → AssumeRoleWithWebIdentity
  │
  └── secretsmanager:GetSecretValue
        Resource: northstar/build-ns-test-dev/db-password
        ✅ Allowed (matches IAM resource ARN)

        Resource: northstar/payments-dev/stripe-key
        ❌ Denied (does not match IAM resource ARN + explicit deny)
```

#### Jenkins Pipeline Accessing a Secret

```
Jenkins Pipeline (folder: build-ns-test-dev)
  │
  ├── Credentials Provider discovers secrets via ListSecrets
  │     └── Filters by tag: jenkins:credentials:folder = build-ns-test-dev
  │
  ├── Pipeline requests credential "db-password"
  │     └── Plugin resolves to: northstar/build-ns-test-dev/db-password
  │
  ├── AssumeRole → northstar-jenkins-build-ns-test-dev-secrets
  │
  └── secretsmanager:GetSecretValue
        Resource: northstar/build-ns-test-dev/db-password
        ✅ Allowed
```

---

## 7. Jenkins Plugin Integration

### 7.1 AWS Secrets Manager Credentials Provider Plugin

- **Version:** 2.222.v376939a_9ffb_b (latest as of 2025-12-30)
- **Purpose:** Surfaces AWS Secrets Manager entries as Jenkins credentials via
  the CredentialsProvider API.
- **Key behavior:** Read-only view of Secrets Manager with 5-minute metadata
  cache.
- **Required IAM:** `secretsmanager:GetSecretValue`,
  `secretsmanager:ListSecrets`, and optionally `kms:Decrypt`.
- **Secret tagging:** Secrets must carry a `jenkins:credentials:type` tag (e.g.,
  `string`, `usernamePassword`, `sshUserPrivateKey`, `certificate`).
- **Naming:** Secret names must match `[a-zA-Z0-9_.-]+`. Since our hierarchical
  naming uses `/`, the plugin's *name transformation* feature (prefix removal)
  can strip the `northstar/{namespace}/` prefix so credentials appear with clean
  IDs inside Jenkins.

### 7.2 AWS Secrets Manager SecretSource Plugin (CasC)

- **Version:** 2.87.v49cc86c50c3b_
- **Purpose:** Allows Jenkins Configuration as Code (CasC) YAML to interpolate
  secrets directly from Secrets Manager using `${secret-name}` syntax.
- **Required IAM:** `secretsmanager:GetSecretValue` (and optionally
  `kms:Decrypt`).
- **Use case:** Bootstrapping Jenkins credentials, admin passwords, LDAP bind
  passwords, and other configuration secrets without storing them in Git.
- **JSON support:** `${json:field:${secret-name}}` syntax extracts individual
  fields from JSON-structured secrets.

### 7.3 Folder-Scoping Feature (PR #348 — In Progress)

- **PR:** [jenkinsci/aws-secrets-manager-credentials-provider-plugin#348](https://github.com/jenkinsci/aws-secrets-manager-credentials-provider-plugin/pull/348)
- **Status:** Open, ready for review (as of 2026-03-28).
- **Feature:** Adds a `jenkins:credentials:folder` tag to scope credentials to
  specific Jenkins folders. Supports hierarchical matching (child folders
  inherit access).
- **Impact on NorthStar:** This feature maps directly to our namespace-as-folder
  model. When merged, a secret tagged with
  `jenkins:credentials:folder = build-ns-test-dev` will only be visible to
  pipelines running inside the `build-ns-test-dev` Jenkins folder, providing
  an additional layer of namespace isolation inside Jenkins.
- **Caveat:** The PR has an open comment noting that AWS tag values do not
  support commas. If multi-folder scoping is needed, the delimiter may change
  to `:`, `+`, or `=` before merge.
- **Recommendation:** Monitor this PR. Once merged, adopt the folder tag as a
  mandatory tag in our Terraform secret module. Until then, rely on the
  namespace-scoped IAM roles for Jenkins isolation.

---

## 8. Migration and Rollout Plan

| Phase | Description                                                                 |
|-------|-----------------------------------------------------------------------------|
| 1     | Platform team provisions Terraform modules for secret creation with enforced naming and tagging. |
| 2     | IAM roles and policies are deployed per namespace in each environment account via Terraform. |
| 3     | Jenkins Credentials Provider and SecretSource plugins are installed and configured per environment. |
| 4     | Pilot with 1–2 namespaces in `dev` to validate end-to-end flow (pod + Jenkins). |
| 5     | Onboard remaining namespaces incrementally, with team self-service via Terraform PRs. |
| 6     | When PR #348 merges, add `jenkins:credentials:folder` tag to all secrets and enable folder scoping. |

---

## 9. Risks and Mitigations

| Risk                                              | Likelihood | Impact | Mitigation                                                                 |
|---------------------------------------------------|------------|--------|----------------------------------------------------------------------------|
| Overly broad IAM policy grants cross-namespace access | Medium     | High   | Explicit deny in workload roles; automated policy validation in CI.        |
| Jenkins folder-scoping PR does not merge          | Low        | Medium | IAM-based isolation is the primary control; folder-scoping is defense-in-depth. |
| Secret name collision across namespaces           | Low        | Low    | Namespace prefix in the naming convention prevents collisions.             |
| AWS account secret limit (500K) reached           | Very Low   | Medium | Monitor via CloudWatch; consider secret consolidation (JSON secrets) if needed. |
| Team creates secrets outside the naming convention | Medium     | Medium | SCP or IAM boundary denying `CreateSecret` without the `northstar/` prefix. |

---

## 10. References

- [AWS Prescriptive Guidance — Hierarchical Naming Convention for Secrets](https://docs.aws.amazon.com/prescriptive-guidance/latest/secure-sensitive-data-secrets-manager-terraform/naming-convention.html)
- [AWS Secrets Manager — Identity-Based Policies](https://docs.aws.amazon.com/secretsmanager/latest/userguide/auth-and-access_iam-policies.html)
- [AWS Secrets Manager — Cross-Account Access](https://docs.aws.amazon.com/secretsmanager/latest/userguide/auth-and-access_examples_cross.html)
- [Jenkins Plugin — AWS Secrets Manager Credentials Provider](https://plugins.jenkins.io/aws-secrets-manager-credentials-provider)
- [Jenkins Plugin — AWS Secrets Manager SecretSource](https://plugins.jenkins.io/aws-secrets-manager-secret-source)
- [PR #348 — Folder-Based Credential Scoping](https://github.com/jenkinsci/aws-secrets-manager-credentials-provider-plugin/pull/348)
