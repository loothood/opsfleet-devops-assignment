locals {
  karpenter_namespace = "karpenter"
}

# ---------------------------------------------------------------------------
# Karpenter IAM — controller role via EKS Pod Identity
# ---------------------------------------------------------------------------
module "karpenter" {
  source  = "terraform-aws-modules/eks/aws//modules/karpenter"
  version = "~> 20.11"

  cluster_name = module.eks.cluster_name

  # Use EKS Pod Identity (recommended over IRSA for new clusters)
  enable_pod_identity             = true
  create_pod_identity_association = true

  # Allow Karpenter to manage nodes
  node_iam_role_additional_policies = {
    AmazonSSMManagedInstanceCore = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
  }

  tags = {
    Terraform   = "true"
    Environment = "demo"
  }
}

# ---------------------------------------------------------------------------
# Karpenter Helm chart
# ---------------------------------------------------------------------------
resource "helm_release" "karpenter" {
  namespace        = local.karpenter_namespace
  create_namespace = true

  name       = "karpenter"
  repository = "oci://public.ecr.aws/karpenter"
  chart      = "karpenter"
  version    = var.karpenter_version
  wait       = true

  values = [
    <<-EOT
    settings:
      clusterName: ${module.eks.cluster_name}
      clusterEndpoint: ${module.eks.cluster_endpoint}
      interruptionQueue: ${module.karpenter.queue_name}
    serviceAccount:
      annotations:
        eks.amazonaws.com/role-arn: ${module.karpenter.iam_role_arn}
    tolerations:
      - key: CriticalAddonsOnly
        operator: Exists
    nodeSelector:
      role: system
    EOT
  ]

  depends_on = [
    module.eks,
    module.karpenter,
  ]
}
