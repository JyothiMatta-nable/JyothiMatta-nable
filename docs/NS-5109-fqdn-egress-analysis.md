# NS-5109: FQDN-Based Egress Filtering on EKS Managed Node Groups

## Analysis Summary

**Date:** 2026-04-24
**Context:** ARC rollout (NS-5109). All 6 clusters have the `ApplicationNetworkPolicy` CRD and `NETWORK_POLICY_ENFORCING_MODE=standard`, but FQDN filtering is non-functional on managed node groups.

**Bottom line:** FQDN-based egress filtering via `ApplicationNetworkPolicy` is **exclusive to EKS Auto Mode** and cannot currently be made to work on managed node groups. AWS has no announced timeline for extending support. Practical alternatives exist but each has trade-offs.

---

## Table of Contents

1. [Architecture Overview](#architecture-overview)
2. [Q1: Does the controller support FQDN on managed node groups?](#q1-does-the-controller-support-fqdn-on-managed-node-groups)
3. [Q2: Roadmap for extending FQDN beyond Auto Mode](#q2-roadmap-for-extending-fqdn-beyond-auto-mode)
4. [Q3: Standalone controller deployment feasibility](#q3-standalone-controller-deployment-feasibility)
5. [Q4: Route 53 DNS Firewall alternative](#q4-route-53-dns-firewall-alternative)
6. [Recommended Path Forward](#recommended-path-forward)
7. [References](#references)

---

## Architecture Overview

The EKS network policy stack consists of two components:

| Component | Role | Where it runs |
|---|---|---|
| **Network Policy Controller** (`amazon-network-policy-controller-k8s`) | Watches `NetworkPolicy`, `ApplicationNetworkPolicy`, and `ClusterNetworkPolicy` resources. Resolves them into `PolicyEndpoint` / `ClusterPolicyEndpoint` CRs containing the materialized rules. | EKS control plane (managed), or self-managed on dataplane nodes |
| **Network Policy Agent** (`aws-network-policy-agent`) | DaemonSet that reads `PolicyEndpoint` CRs and programs eBPF probes on each pod's veth interface to enforce rules. | DaemonSet on worker nodes (bundled with VPC CNI >= v1.14.0) |

For FQDN filtering specifically, the flow adds critical steps:

1. Controller writes `domainName` strings (not resolved IPs) into `PolicyEndpoint.spec.egress[].domainName`.
2. The **node agent** intercepts pod DNS queries through a **DNS proxy** that filters requests against the allow-listed domains.
3. Allowed DNS requests are forwarded to CoreDNS -> Route 53 Resolver.
4. Resolved IPs (with TTL) are written into an **eBPF map**.
5. eBPF probes on the pod veth enforce egress filtering at the IP layer, with validity tied to DNS TTL.

The DNS proxy (step 2) and the FQDN-aware eBPF map management (steps 4-5) are **only implemented in the EKS Auto Mode node agent**. The open-source `aws-network-policy-agent` that ships with VPC CNI on managed node groups does not contain this functionality.

---

## Q1: Does the controller support FQDN on managed node groups?

**No.** The AWS documentation states explicitly:

> "DNS based rules defined using the `ApplicationNetworkPolicy` are only applicable to workloads running in EKS Auto Mode-launched EC2 instances."
>
> -- [EKS Auto Mode Network Policies documentation](https://docs.aws.amazon.com/eks/latest/userguide/auto-net-pol.html)

And from the AWS blog post (December 2025):

> "EKS Auto (v1.29+) existing and new clusters support both Admin and DNS-based network policies. [...] EC2-based EKS clusters support Admin network policies."
>
> -- [Enhanced Network Policy Capabilities blog](https://aws.amazon.com/blogs/containers/enhance-amazon-eks-network-security-posture-with-dns-and-admin-network-policies/)

### Why it doesn't work on managed node groups

The controller side (`amazon-network-policy-controller-k8s`) works correctly on both Auto Mode and managed node groups -- it will accept `ApplicationNetworkPolicy` resources with `domainNames` and create `PolicyEndpoint` objects with `domainName` fields populated. This is why the CRD is present and resources can be created without error.

However, enforcement fails because:

1. **The open-source `aws-network-policy-agent`** (shipped with VPC CNI on managed/self-managed nodes) only handles `ipBlock`/CIDR-based rules. It ignores the `domainName` field in `PolicyEndpoint` egress entries.
2. **EKS Auto Mode nodes run an enhanced, AWS-managed node agent** that includes the DNS proxy and FQDN-aware eBPF map management. This enhanced agent is not available as an open-source component or as a separate installation for non-Auto Mode nodes.
3. EKS Auto Mode nodes have architectural differences: DNS queries from pods always go through a **node-local DNS server** (not directly to CoreDNS), which is where the filtering proxy is inserted.

### Mixed-mode clusters

If a cluster has both Auto Mode and managed node groups, FQDN rules only apply to pods on Auto Mode nodes. The documentation warns:

> "If you are running a mixed mode cluster [...] your DNS-based rules are only effective in the EKS Auto mode worker nodes."

---

## Q2: Roadmap for extending FQDN beyond Auto Mode

### Current roadmap status

| Item | Status | Link |
|---|---|---|
| `containers-roadmap#2180` - DNS-based policy support | **Closed** (2026-03-31) as "shipped in Auto Mode" | [GitHub](https://github.com/aws/containers-roadmap/issues/2180) |
| `containers-roadmap#2801` - ANP support for standard EKS clusters | **Open** (2026-04-14), 15 upvotes | [GitHub](https://github.com/aws/containers-roadmap/issues/2801) |
| `aws-network-policy-agent#446` - FQDN egress filtering | **Closed** -> redirected to roadmap | [GitHub](https://github.com/aws/aws-network-policy-agent/issues/446) |
| `aws-network-policy-agent#431` - FQDN egress support | **Closed** -> redirected to roadmap | [GitHub](https://github.com/aws/aws-network-policy-agent/issues/431) |

### Key signals

- **`containers-roadmap#2180`** was closed on 2026-03-31 by an AWS maintainer with the comment: *"This is supported on EKS Auto via Application Network Policies."* Multiple community members objected that the issue should not be closed without managed/self-managed node support.
- A community member created **`containers-roadmap#2801`** on 2026-04-14 specifically requesting ANP support for standard EKS clusters. It was labeled `EKS` and `EKS Networking` by AWS staff (`mikestef9`) but has no commitment or timeline.
- One community member noted: *"without self-managed node support I don't think [#2180] should be closed. Based on the current product direction it seems like EKS auto ought to be treated as a separate product."*

### Assessment

There is **no committed timeline** for FQDN support on managed node groups. The feature request is in the "Proposed" state. Given that it was just filed (April 2026) and Auto Mode support shipped only in December 2025, it is reasonable to expect this will take multiple quarters if it happens at all -- AWS may be using FQDN as a differentiator to drive Auto Mode adoption.

---

## Q3: Standalone controller deployment feasibility

### Controller: deployable, but insufficient

The `amazon-network-policy-controller-k8s` can be deployed standalone:

- The README explicitly documents self-managed deployment: `make deploy-controller-on-dataplane`
- Prerequisites are Kubernetes 1.25+ and VPC CNI v1.14.0+
- No IAM policies required; no AWS API calls made
- It is a standard Kubernetes controller with no Auto Mode checks in code

However, **deploying the controller alone does not enable FQDN filtering**. The controller only materializes `PolicyEndpoint` objects with `domainName` strings. It performs no DNS resolution. The actual FQDN enforcement requires:

1. A DNS proxy that intercepts pod DNS queries and filters by allowed domains
2. An eBPF map management layer that stores resolved IPs with TTL
3. eBPF probes that reference these maps for IP-layer enforcement

None of these components are available outside EKS Auto Mode's managed node agent.

### Could the open-source agent be patched?

The `aws-network-policy-agent` repository is open source (Apache 2.0), but:

- The FQDN enforcement logic (DNS proxy + eBPF maps) has not been upstreamed to the open-source repo
- The open-source agent's eBPF programs only handle CIDR-based rules
- Building and maintaining a fork with FQDN support would require significant engineering effort and ongoing maintenance
- This approach is not viable for production use

### Verdict

**Deploying the controller standalone will not enable FQDN filtering on managed node groups.** The bottleneck is the node agent, not the controller.

---

## Q4: Route 53 DNS Firewall alternative

### Overview

Route 53 DNS Firewall filters outbound DNS queries at the VPC Route 53 Resolver level. It can block or allow queries to specific domains before DNS resolution completes.

### Capabilities

| Feature | Supported |
|---|---|
| Domain-based allow/block lists | Yes |
| Wildcard domain matching | Yes |
| VPC-level enforcement | Yes |
| Per-namespace scoping | **No** |
| Per-pod scoping | **No** |
| Per-security-group scoping | **No** |
| Audit/alert mode | Yes |

### Limitations for NS-5109 use case

1. **VPC-wide scope only:** DNS Firewall rules apply to the entire VPC. There is no mechanism to scope rules to specific pods, namespaces, or even EC2 instances. In multi-tenant clusters, this means:
   - Allowing `api.stripe.com` for one namespace allows it for every pod in the VPC
   - Blocking a domain blocks it for all workloads, including infrastructure components

2. **No Kubernetes awareness:** DNS Firewall operates at the VPC/Route 53 layer with no knowledge of Kubernetes constructs. Query logs include `srcaddr` (pod IP) but not pod name, namespace, or labels. Correlation requires external tooling.

3. **Complementary, not replacement:** AWS documentation describes DNS Firewall as complementary to EKS network policies:
   > "EKS DNS-based network policies provide pod-level egress control [...] while DNS Firewall provides VPC-wide protection against known malicious domains and enforces organization-wide blocklists."

4. **Coarse-grained only:** DNS Firewall is suited for VPC-wide blocklists (e.g., blocking known C2 domains) rather than fine-grained per-namespace egress controls.

### Could per-namespace scoping be achieved?

There is no native mechanism. Theoretical workarounds include:

- **Per-namespace VPCs:** Defeats the purpose of shared clusters
- **Custom DNS server per namespace:** Extremely complex, fragile, and operationally expensive
- **Sidecar DNS proxy (e.g., Envoy):** Would work but adds latency, operational complexity, and is essentially reimplementing what Cilium/Calico provide natively

### Verdict

**Route 53 DNS Firewall cannot replace per-namespace FQDN filtering.** It is useful as a VPC-wide safety net (blocking known-bad domains) but cannot provide the granular, namespace-scoped egress controls needed for NS-5109.

---

## Recommended Path Forward

### Short-term options (available now)

| Option | Effort | Pros | Cons |
|---|---|---|---|
| **1. Migrate to EKS Auto Mode** | High | Native FQDN support, AWS-managed, future-proof | Major migration effort; requires re-evaluation of node management, instance types, and operational procedures |
| **2. Deploy Cilium as secondary CNI** | Medium | Mature FQDN filtering, CiliumNetworkPolicy, audit mode | Dual-CNI complexity; Cilium DaemonSet overhead; upgrade/maintenance burden |
| **3. Use `konsole-is/fqdn-controller`** | Low | Lightweight; resolves FQDNs to IPs and injects them into standard NetworkPolicy `ipBlock` rules | Not suitable for highly dynamic DNS; brief connectivity gaps during IP rotation; small community project (25 stars) |
| **4. Deploy Route 53 DNS Firewall (VPC-wide)** | Low | Quick to deploy; blocks known-bad domains | VPC-wide only; no namespace scoping; does not satisfy per-namespace egress requirements |
| **5. IP-based NetworkPolicy with automation** | Medium | Works with existing VPC CNI stack | Requires DNS-to-IP resolution pipeline; IPs change; operationally fragile at scale |

### Recommended approach

**For NS-5109 (ARC rollout), the recommended strategy is:**

1. **Immediate:** Deploy Route 53 DNS Firewall as a VPC-wide safety net to block known-bad domains and establish baseline protection across all 6 clusters. This is quick, low-risk, and adds defense-in-depth regardless of the FQDN solution chosen.

2. **Near-term:** Evaluate `konsole-is/fqdn-controller` or a similar lightweight FQDN-to-NetworkPolicy controller for the most critical namespace-level egress restrictions. This bridges the gap with minimal operational impact, though it requires acceptance of limitations around dynamic DNS.

3. **Medium-term:** Monitor `containers-roadmap#2801` for AWS progress on ANP support for standard EKS clusters. Upvote the issue and add the NS-5109 use case to increase visibility.

4. **Long-term:** If FQDN support for managed node groups is not delivered within a reasonable timeframe, evaluate migration to EKS Auto Mode or adoption of Cilium as the primary CNI.

### What NOT to do

- **Do not attempt to deploy the network policy controller standalone** expecting FQDN to work. The controller is not the bottleneck; the node agent is.
- **Do not rely solely on Route 53 DNS Firewall** as a replacement for per-namespace FQDN filtering. The VPC-wide scope makes it unsuitable for tenant isolation.
- **Do not fork the open-source network policy agent** to add FQDN support. The engineering and maintenance cost is prohibitive.

---

## References

| Resource | Link |
|---|---|
| EKS Auto Mode Network Policy docs | https://docs.aws.amazon.com/eks/latest/userguide/auto-net-pol.html |
| AWS blog: Enhanced Network Policy Capabilities | https://aws.amazon.com/blogs/containers/enhance-amazon-eks-network-security-posture-with-dns-and-admin-network-policies/ |
| AWS blog: DNS and Admin Network Policies | https://aws.amazon.com/blogs/containers/amazon-eks-introduces-enhanced-network-policy-capabilities/ |
| `amazon-network-policy-controller-k8s` repo | https://github.com/aws/amazon-network-policy-controller-k8s |
| `aws-network-policy-agent` repo | https://github.com/aws/aws-network-policy-agent |
| Roadmap: DNS-based policy (#2180, closed) | https://github.com/aws/containers-roadmap/issues/2180 |
| Roadmap: ANP for standard EKS (#2801, open) | https://github.com/aws/containers-roadmap/issues/2801 |
| Community workaround: `konsole-is/fqdn-controller` | https://github.com/konsole-is/fqdn-controller |
| Route 53 DNS Firewall docs | https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver-dns-firewall.html |
