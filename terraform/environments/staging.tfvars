aws_region      = "eu-north-1"
cluster_name    = "eks-karpenter-staging"
cluster_version = "1.35"
vpc_cidr        = "10.1.0.0/16"

karpenter_version = "1.0.6"

system_instance_type    = "t3.medium"
system_min_size         = 2
system_desired_size     = 2
system_max_size         = 3

karpenter_cpu_limit    = "50"
karpenter_memory_limit = "100Gi"

single_nat_gateway = true

environment = "staging"
