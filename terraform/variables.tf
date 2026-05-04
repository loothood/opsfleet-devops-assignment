variable "aws_region" {
  description = "AWS region to deploy resources"
  type        = string
  default     = "eu-north-1"
}

variable "cluster_name" {
  description = "EKS cluster name"
  type        = string
  default     = "eks-karpenter-demo"
}

variable "cluster_version" {
  description = "Kubernetes version"
  type        = string
  default     = "1.35"
}

variable "vpc_cidr" {
  description = "VPC CIDR block"
  type        = string
  default     = "10.0.0.0/16"
}

variable "karpenter_version" {
  description = "Karpenter Helm chart version"
  type        = string
  default     = "1.0.6"
}

variable "environment" {
  description = "Environment name (dev / staging / prod)"
  type        = string
  default     = "dev"
}

# ─── System node group ───────────────────────────────────────────────────────

variable "system_instance_type" {
  description = "EC2 instance type for the system node group"
  type        = string
  default     = "t3.medium"
}

variable "system_min_size" {
  description = "Minimum number of system nodes"
  type        = number
  default     = 1
}

variable "system_desired_size" {
  description = "Desired number of system nodes"
  type        = number
  default     = 1
}

variable "system_max_size" {
  description = "Maximum number of system nodes"
  type        = number
  default     = 2
}

# ─── Karpenter limits ────────────────────────────────────────────────────────

variable "karpenter_cpu_limit" {
  description = "Max total CPU Karpenter can provision"
  type        = string
  default     = "20"
}

variable "karpenter_memory_limit" {
  description = "Max total memory Karpenter can provision"
  type        = string
  default     = "40Gi"
}

# ─── Network ─────────────────────────────────────────────────────────────────

variable "single_nat_gateway" {
  description = "Use a single NAT gateway (true = cheaper, false = full HA)"
  type        = bool
  default     = true
}
