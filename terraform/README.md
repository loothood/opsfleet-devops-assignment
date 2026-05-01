# EKS + Karpenter + Graviton + Spot — Terraform

Provisions a production-ready EKS cluster with Karpenter autoscaler configured
to use **AWS Graviton (ARM64) Spot instances** for cost-efficient workloads.
Supports **dev / staging / prod** environments via `tfvars` files.

## Architecture overview

```
VPC (CIDR per environment)
├── 3x Public subnets   — NAT gateways, load balancers
└── 3x Private subnets  — EKS nodes (tagged for Karpenter discovery)

EKS Cluster (Kubernetes 1.31)
├── Managed Node Group "system" (On-Demand, size varies by env)
│   └── Runs: CoreDNS, kube-proxy, Karpenter controller
│       (tainted CriticalAddonsOnly=true:NoSchedule)
└── Karpenter-managed nodes (provisioned on demand)
    └── NodePool "graviton-spot"
        ├── ARM64 only (Graviton 2 & 3)
        ├── Spot preferred → On-Demand fallback
        └── Instance types: t4g, m6g, m7g, c6g, c7g
```

## Environments

Each environment has its own tfvars file under environments/.
In a real multi-account setup each environment would be deployed into a
separate AWS account (dev / staging / prod) for blast-radius isolation.
Different VPC CIDRs allow VPC Peering between environments if needed.

| | dev | staging | prod |
|---|---|---|---|
| VPC CIDR | 10.0.0.0/16 | 10.1.0.0/16 | 10.2.0.0/16 |
| System nodes | 1x t3.medium | 2x t3.medium | 2x t3.large |
| NAT Gateway | 1 (cost saving) | 1 (cost saving) | 1 per AZ (HA) |
| Karpenter CPU limit | 20 cores | 50 cores | 100 cores |
| Karpenter memory limit | 40Gi | 100Gi | 200Gi |

## Key design decisions

| Decision | Reason |
|---|---|
| Graviton (ARM64) | Up to 40% better price/performance vs x86 |
| Spot instances | Up to 70% cheaper than On-Demand |
| Spot to On-Demand fallback | Karpenter handles automatically |
| SQS interruption queue | Karpenter drains nodes 2 min before Spot reclaim |
| System node group x86 On-Demand | Keeps Karpenter + CoreDNS stable |
| EKS Pod Identity | Simpler than IRSA, no OIDC thumbprint needed |
| Single NAT in dev/staging | Saves ~$32/month per env |
| Per-env tfvars | Single codebase, environment-specific sizing |

## Prerequisites

- Terraform >= 1.9
- AWS CLI configured (aws configure)
- kubectl installed

## Usage

```bash
# 1. Initialise (once)
terraform init

# 2. Deploy dev
terraform apply -var-file=environments/dev.tfvars

# Deploy staging
terraform apply -var-file=environments/staging.tfvars

# Deploy prod
terraform apply -var-file=environments/prod.tfvars
```

Apply takes ~15 minutes — EKS control plane provisioning is slow by design.

```bash
# 3. Configure kubectl after apply
aws eks update-kubeconfig --region eu-north-1 --name eks-karpenter-dev

# 4. Verify Karpenter
kubectl get pods -n karpenter
kubectl get nodepool
kubectl get ec2nodeclass
```

## Testing Karpenter scaling

```bash
kubectl scale deployment inflate --replicas=5
kubectl logs -n karpenter -l app.kubernetes.io/name=karpenter -f
kubectl get nodes -w

# Scale down to trigger consolidation
kubectl scale deployment inflate --replicas=0
```

## Cleanup

```bash
kubectl delete deployment inflate  # if deployed
terraform destroy -var-file=environments/dev.tfvars
```

## Variables

| Name | Default | Description |
|---|---|---|
| aws_region | eu-north-1 | AWS region |
| cluster_name | eks-karpenter-demo | EKS cluster name |
| cluster_version | 1.31 | Kubernetes version |
| vpc_cidr | 10.0.0.0/16 | VPC CIDR |
| environment | dev | dev / staging / prod |
| system_instance_type | t3.medium | System node instance type |
| system_min_size | 1 | Min system nodes |
| system_desired_size | 1 | Desired system nodes |
| system_max_size | 2 | Max system nodes |
| karpenter_version | 1.0.6 | Karpenter Helm chart version |
| karpenter_cpu_limit | 20 | Max CPU Karpenter can provision |
| karpenter_memory_limit | 40Gi | Max memory Karpenter can provision |
| single_nat_gateway | true | Single NAT or one per AZ |
