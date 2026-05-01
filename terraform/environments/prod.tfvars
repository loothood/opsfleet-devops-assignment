aws_region      = "eu-north-1"
cluster_name    = "eks-karpenter-prod"
cluster_version = "1.31"
vpc_cidr        = "10.2.0.0/16"

karpenter_version = "1.0.6"

system_instance_type    = "t3.large"
system_min_size         = 2
system_desired_size     = 2
system_max_size         = 4

karpenter_cpu_limit    = "100"
karpenter_memory_limit = "200Gi"

single_nat_gateway = false

environment = "prod"
