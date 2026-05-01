# Cloud Architecture Design — Innovate Inc.

## Overview

This document describes the AWS cloud architecture for **Innovate Inc.**, a startup deploying a web application with a Python/Flask REST API backend, React SPA frontend, and PostgreSQL database. The design is optimised for a low initial load with a clear path to scale to millions of users, while maintaining security, reliability, and cost-efficiency.

**Cloud provider chosen: AWS**

AWS was selected over GCP due to its broader managed service ecosystem, more mature Kubernetes tooling (EKS + Karpenter), and the team's existing work with Terraform AWS modules. GCP would also be a valid choice; the architectural principles remain identical.

---

## 1. Cloud Environment Structure

### Recommendation: 4-Account AWS Organisation

```
AWS Organisation (root management account)
├── Management Account     — billing, SSO, audit logs, GuardDuty aggregation
├── Development Account    — dev/feature branch environments
├── Staging Account        — pre-production, mirrors prod topology
└── Production Account     — live traffic, stricter IAM, extra guardrails
```

### Justification

| Concern | Why separate accounts |
|---|---|
| **Blast radius** | A misconfiguration or breach in dev cannot affect production — accounts are hard security boundaries |
| **Billing visibility** | Per-account Cost Explorer makes it easy to track infra spend per environment |
| **IAM simplicity** | Developers get broad access in dev, read-only in staging, zero standing access in prod (break-glass only) |
| **Compliance** | Sensitive production data is isolated; easier to scope PCI/SOC2 audit boundary |
| **Service quotas** | Each account has independent quotas - a runaway dev load test cannot exhaust prod limits |

AWS Control Tower is used to bootstrap the organisation, enforce account-level SCPs (Service Control Policies), and provide centralised CloudTrail logging to an immutable S3 bucket in the Management account.

---

## 2. Network Design

### High-Level Diagram

```mermaid
graph TB
    Internet["🌐 Internet"]

    subgraph CF["CloudFront + WAF"]
        CDN["CloudFront Distribution"]
        WAF["AWS WAF"]
    end

    subgraph VPC["Production VPC  10.0.0.0/16"]
        subgraph PUB["Public Subnets  /24  ×3 AZ"]
            ALB["Application Load Balancer"]
            NAT["NAT Gateways"]
        end

        subgraph PRIV["Private Subnets  /20  ×3 AZ"]
            EKS["EKS Node Group\n(Karpenter-managed\nGraviton Spot)"]
        end

        subgraph DB["Database Subnets  /24  ×3 AZ"]
            RDS["RDS PostgreSQL\nMulti-AZ"]
        end
    end

    S3["S3 — Static Assets"]

    Internet --> WAF --> CDN
    CDN --> S3
    CDN --> ALB
    ALB --> EKS
    EKS --> RDS
    EKS --> NAT --> Internet
```

### VPC Architecture

Each environment (dev, staging, prod) has its own VPC with three subnet tiers across **3 Availability Zones**:

| Tier | CIDR example | What lives here |
|---|---|---|
| **Public** | `10.0.0.0/24` – `10.0.2.0/24` | ALB, NAT Gateways — no application pods |
| **Private** | `10.0.16.0/20` – `10.0.32.0/20` | EKS nodes, all application workloads |
| **Database** | `10.0.48.0/24` – `10.0.50.0/24` | RDS only, no route to internet |

Private and database subnets have **no direct internet route**. Outbound traffic from pods exits through NAT Gateways in the public subnets. The database subnet has no NAT route at all — RDS is unreachable from the internet by design.

### Network Security Controls

| Layer | Control | Purpose |
|---|---|---|
| **Edge** | AWS WAF on CloudFront | Block OWASP Top 10, rate limiting, geo-blocking |
| **Edge** | AWS Shield Standard | DDoS protection (free, always-on) |
| **VPC** | Security Groups on ALB | Allow 443 inbound from CloudFront only (via managed prefix list) |
| **VPC** | Security Groups on EKS nodes | Allow inbound only from ALB SG |
| **VPC** | Security Groups on RDS | Allow 5432 inbound only from EKS node SG |
| **VPC** | Network ACLs | Stateless deny rules as secondary layer on subnet boundaries |
| **DNS** | Route 53 private hosted zone | Internal service discovery without public DNS exposure |
| **Secrets** | AWS Secrets Manager | DB credentials and API keys; never in environment variables or ConfigMaps |
| **Encryption** | TLS 1.2+ enforced on ALB and CloudFront | Data in transit encrypted end-to-end |
| **Encryption** | RDS storage encrypted at rest with KMS | Data at rest encrypted |

VPC Flow Logs are enabled and shipped to CloudWatch Logs for network anomaly detection.

---

## 3. Compute Platform

### Full Architecture Diagram

```mermaid
graph TB
    Dev["Developer\npushes code"]

    subgraph CICD["CI/CD — GitHub Actions"]
        Test["Run tests\nlint / pytest / jest"]
        Build["Build Docker image\nmulti-arch amd64+arm64"]
        Push["Push to ECR\ntagged by git SHA"]
        Deploy["kubectl rollout\nor ArgoCD sync"]
    end

    subgraph ECR["Amazon ECR"]
        BackendImg["backend:abc1234"]
        FrontendImg["frontend:abc1234"]
    end

    subgraph EKS["EKS Cluster"]
        subgraph System["System Node Group\n2× t3.medium  On-Demand"]
            Karpenter["Karpenter\ncontroller"]
            CoreDNS["CoreDNS"]
            ArgoCD["ArgoCD"]
        end

        subgraph App["Karpenter-managed nodes\nGraviton Spot → On-Demand fallback"]
            Backend["backend\nDeployment\n2–50 replicas"]
            Frontend["frontend\nnginx\n2–10 replicas"]
            HPA["HPA\nCPU + custom metrics"]
        end
    end

    subgraph Data["Data Layer"]
        RDS["RDS PostgreSQL\nMulti-AZ"]
        ElastiCache["ElastiCache Redis\n(sessions / cache)"]
        S3["S3\n(uploads / static)"]
    end

    Dev --> Test --> Build --> Push --> Deploy
    Push --> ECR
    Deploy --> EKS
    Backend --> RDS
    Backend --> ElastiCache
    Backend --> S3
```

### EKS Cluster Setup

The EKS cluster configuration is automated with Terraform — see [`../terraform/`](../terraform/) for the full implementation. Key design decisions:

**System node group (stable, On-Demand):**
- 2× `t3.medium` x86 On-Demand instances
- Tainted `CriticalAddonsOnly=true:NoSchedule`
- Runs: Karpenter controller, CoreDNS, ArgoCD, cluster add-ons
- These nodes are always available regardless of Spot market conditions

**Application nodes (Karpenter-managed):**
- ARM64 Graviton instances (`t4g`, `m6g`, `m7g`, `c6g`, `c7g`)
- Spot capacity preferred, automatic On-Demand fallback
- SQS interruption queue — Karpenter gracefully drains nodes before Spot reclaim
- Consolidation policy: nodes are removed when underutilised after 30 seconds

### Scaling Strategy

| Mechanism | Scope | Trigger |
|---|---|---|
| **HPA** (Horizontal Pod Autoscaler) | Pod replicas | CPU > 70%, or custom metrics (requests/sec via KEDA) |
| **Karpenter** | Node provisioning | Pending pods that cannot be scheduled |
| **Karpenter consolidation** | Node removal | Underutilised nodes merged to fewer larger nodes |

Minimum replicas per Deployment are set to **2** (across different AZs via `topologySpreadConstraints`) to ensure zero downtime during node interruptions.

### Containerisation

**Image build:**
- Multi-stage Dockerfiles — builder stage compiles/installs deps, final stage is minimal (`python:3.12-slim` / `nginx:alpine`)
- Multi-architecture builds (`amd64` + `arm64`) using `docker buildx` in CI — required because Karpenter runs Graviton (arm64) nodes
- Images tagged by **git SHA** (e.g. `backend:a3f9c12`) — never `latest` in production

**Registry:**
- Amazon ECR (private) in each account
- ECR lifecycle policy: keep last 30 images, delete untagged images after 1 day
- Image scanning (ECR enhanced scanning with Inspector) on every push

**Deployment:**
- ArgoCD running in the cluster — GitOps model
- Application state is declared in a `k8s/` directory in the repo (Helm charts or Kustomize overlays per environment)
- CI pushes a new image tag → opens a PR to update the image tag in the config repo → ArgoCD auto-syncs on merge to main

**Resource requests/limits** are set on every container to enable accurate scheduling and HPA:
```yaml
resources:
  requests:
    cpu: 250m
    memory: 256Mi
  limits:
    cpu: 1000m
    memory: 512Mi
```

---

## 4. Database

### Recommendation: Amazon RDS for PostgreSQL

**Chosen service: RDS PostgreSQL** (managed) over self-hosted on EC2 or Aurora.

| Option | Why not |
|---|---|
| Self-hosted on EC2 | Manual patching, no managed backups, we own HA — too much operational overhead for a small team |
| Aurora PostgreSQL | Better for very high throughput; roughly 2× the cost of RDS for the initial load profile |
| **RDS PostgreSQL** ✅ | Fully managed, Multi-AZ HA, automated backups, easy to right-size, Aurora-compatible migration path when needed |

### Configuration

```
Primary instance:   db.t4g.medium (Graviton, cost-efficient)
Standby instance:   automatic Multi-AZ replica in different AZ
Storage:            gp3, 100 GB initial, autoscaling enabled up to 1 TB
PostgreSQL version: 16 (latest LTS)
Encryption:         KMS-managed key, enabled at rest
```

### High Availability

RDS Multi-AZ keeps a **synchronous standby replica** in a separate AZ. AWS performs automatic failover in 1–2 minutes if the primary instance becomes unavailable. The application connects via the **RDS endpoint DNS name** which automatically points to the current primary — no application changes needed during failover.

### Backups and Disaster Recovery

| Mechanism | Config | RPO / RTO |
|---|---|---|
| **Automated backups** | Daily snapshot + continuous transaction log shipping | RPO ≤ 5 min, RTO ~15 min |
| **Backup retention** | 7 days (dev), 35 days (prod) | Point-in-time restore to any second |
| **Cross-region snapshot copy** | Daily snapshot copied to `us-west-2` | RPO 24h for region-level disaster |
| **Manual snapshot before migrations** | Triggered by CI pipeline pre-deploy | Instant rollback point |

Backup restore is tested quarterly in a dedicated restore-test environment (automated runbook in CI).

### Connection Management

Application pods connect to RDS via **RDS Proxy**:
- RDS Proxy maintains a connection pool — prevents connection exhaustion during traffic spikes (Flask apps open a new DB connection per request by default)
- Credentials fetched from Secrets Manager by RDS Proxy — no DB passwords in application config
- IAM authentication enforced — no static passwords

---

## 5. Cost Optimisation Summary

| Practice | Estimated saving |
|---|---|
| Graviton instances for EKS nodes | ~20% vs x86 equivalent |
| Spot instances for application nodes | ~60–70% vs On-Demand |
| RDS `t4g` Graviton instance class | ~20% vs `t3` |
| S3 + CloudFront for static frontend | Eliminates frontend pod costs |
| Karpenter bin-packing consolidation | Reduces idle node waste |
| Single NAT Gateway in dev/staging | Saves ~$32/month per env |

---

## 6. Path to Scale

The architecture handles growth without redesign:

| Scale milestone | What changes |
|---|---|
| Thousands of users | Karpenter automatically adds nodes; HPA scales pods |
| Tens of thousands | Upgrade RDS instance class; enable ElastiCache for session caching |
| Hundreds of thousands | Migrate to Aurora PostgreSQL for read replicas; add read replica endpoint for read-heavy queries |
| Millions of users | Aurora Global Database for multi-region; consider splitting backend into services; CDN caching tuning |
