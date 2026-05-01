module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 20.11"

  cluster_name    = var.cluster_name
  cluster_version = var.cluster_version

  cluster_endpoint_public_access = true

  # Enable IRSA (IAM Roles for Service Accounts)
  enable_irsa = true

  # EKS add-ons
  cluster_addons = {
    coredns = {
      most_recent = true
    }
    kube-proxy = {
      most_recent = true
    }
    vpc-cni = {
      most_recent    = true
      before_compute = true
    }
    eks-pod-identity-agent = {
      most_recent = true
    }
  }

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  # Small on-demand node group for system workloads (CoreDNS, Karpenter itself)
  # Karpenter will manage all other nodes
  eks_managed_node_groups = {
    system = {
      instance_types = ["t3.medium"]
      ami_type       = "AL2_x86_64"

      min_size     = 2
      max_size     = 3
      desired_size = 2

      labels = {
        role = "system"
      }

      taints = [
        {
          key    = "CriticalAddonsOnly"
          value  = "true"
          effect = "NO_SCHEDULE"
        }
      ]
    }
  }

  # Allow nodes to join the cluster
  enable_cluster_creator_admin_permissions = true

  node_security_group_tags = {
    # Tag required for Karpenter to discover the security group
    "karpenter.sh/discovery" = var.cluster_name
  }

  tags = {
    Terraform   = "true"
    Environment = "demo"
    # Tag required for Karpenter controller
    "karpenter.sh/discovery" = var.cluster_name
  }
}
