output "cluster_name" {
  description = "EKS cluster name"
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "EKS cluster API endpoint"
  value       = module.eks.cluster_endpoint
}

output "cluster_version" {
  description = "Kubernetes version"
  value       = module.eks.cluster_version
}

output "configure_kubectl" {
  description = "Run this command to configure kubectl"
  value       = "aws eks update-kubeconfig --region ${var.aws_region} --name ${module.eks.cluster_name}"
}

output "karpenter_node_iam_role_arn" {
  description = "IAM role ARN used by Karpenter-managed nodes"
  value       = module.karpenter.node_iam_role_arn
}

output "karpenter_queue_name" {
  description = "SQS queue for Spot interruption handling"
  value       = module.karpenter.queue_name
}
