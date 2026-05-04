# ---------------------------------------------------------------------------
# EC2NodeClass — defines HOW nodes are launched (AMI, networking, storage)
# ---------------------------------------------------------------------------
resource "kubectl_manifest" "karpenter_node_class" {
  yaml_body = <<-YAML
    apiVersion: karpenter.k8s.aws/v1
    kind: EC2NodeClass
    metadata:
      name: graviton
    spec:
      # Use the latest Amazon Linux 2023 AMI for ARM64
      amiSelectorTerms:
        - alias: al2023@latest

      # IAM role for the nodes (created by karpenter module)
      role: "${module.karpenter.node_iam_role_name}"

      # Discover subnets and security groups via cluster tag
      subnetSelectorTerms:
        - tags:
            karpenter.sh/discovery: "${var.cluster_name}"

      securityGroupSelectorTerms:
        - tags:
            karpenter.sh/discovery: "${var.cluster_name}"

      blockDeviceMappings:
        - deviceName: /dev/xvda
          ebs:
            volumeSize: 20Gi
            volumeType: gp3
            encrypted: true
            deleteOnTermination: true

      tags:
        Environment: demo
        ManagedBy: karpenter
  YAML

  depends_on = [helm_release.karpenter]
}

# ---------------------------------------------------------------------------
# NodePool — defines WHAT nodes to launch (instance types, capacity type)
# ---------------------------------------------------------------------------
resource "kubectl_manifest" "karpenter_node_pool" {
  yaml_body = <<-YAML
    apiVersion: karpenter.sh/v1
    kind: NodePool
    metadata:
      name: graviton-spot
    spec:
      template:
        metadata:
          labels:
            karpenter.sh/capacity-type: spot
            arch: arm64
        spec:
          nodeClassRef:
            group: karpenter.k8s.aws
            kind: EC2NodeClass
            name: graviton

          requirements:
            # ARM64 / Graviton only
            - key: "kubernetes.io/arch"
              operator: In
              values: ["arm64"]

            # Prefer Spot, fall back to On-Demand automatically
            - key: "karpenter.sh/capacity-type"
              operator: In
              values: ["spot", "on-demand"]

            # Graviton instance families:
            # c6g/c7g = compute optimised
            # m6g/m7g = general purpose
            # r6g/r7g = memory optimised
            # t4g     = burstable (cheap, good for dev)
            - key: "node.kubernetes.io/instance-type"
              operator: In
              values:
                - t4g.medium
                - t4g.large
                - m6g.medium
                - m6g.large
                - m6g.xlarge
                - m7g.medium
                - m7g.large
                - m7g.xlarge
                - c6g.large
                - c6g.xlarge
                - c7g.large
                - c7g.xlarge

            # Run only in private subnets / known AZs
            - key: "topology.kubernetes.io/zone"
              operator: In
              values: ${jsonencode(local.azs)}

      # Scale down idle nodes after 30 seconds (good for demo / cost saving)
      disruption:
        consolidationPolicy: WhenEmptyOrUnderutilized
        consolidateAfter: 30s

      # Safety limits — never provision more than this
      limits:
        cpu: "${var.karpenter_cpu_limit}"
        memory: ${var.karpenter_memory_limit}
  YAML

  depends_on = [kubectl_manifest.karpenter_node_class]
}

# ---------------------------------------------------------------------------
# EC2NodeClass for x86 (amd64) nodes
# ---------------------------------------------------------------------------
resource "kubectl_manifest" "karpenter_node_class_x86" {
  yaml_body = <<-YAML
    apiVersion: karpenter.k8s.aws/v1
    kind: EC2NodeClass
    metadata:
      name: x86
    spec:
      # Latest Amazon Linux 2023 AMI for x86_64
      amiSelectorTerms:
        - alias: al2023@latest

      role: "${module.karpenter.node_iam_role_name}"

      subnetSelectorTerms:
        - tags:
            karpenter.sh/discovery: "${var.cluster_name}"

      securityGroupSelectorTerms:
        - tags:
            karpenter.sh/discovery: "${var.cluster_name}"

      blockDeviceMappings:
        - deviceName: /dev/xvda
          ebs:
            volumeSize: 20Gi
            volumeType: gp3
            encrypted: true
            deleteOnTermination: true

      tags:
        Environment: ${var.environment}
        ManagedBy: karpenter
  YAML

  depends_on = [helm_release.karpenter]
}

# ---------------------------------------------------------------------------
# NodePool for x86 (amd64) — Spot preferred, On-Demand fallback
# For workloads that don't have arm64 builds
# ---------------------------------------------------------------------------
resource "kubectl_manifest" "karpenter_node_pool_x86" {
  yaml_body = <<-YAML
    apiVersion: karpenter.sh/v1
    kind: NodePool
    metadata:
      name: x86-spot
    spec:
      template:
        metadata:
          labels:
            arch: amd64
        spec:
          nodeClassRef:
            group: karpenter.k8s.aws
            kind: EC2NodeClass
            name: x86

          requirements:
            # x86_64 only
            - key: "kubernetes.io/arch"
              operator: In
              values: ["amd64"]

            # Spot preferred, On-Demand fallback
            - key: "karpenter.sh/capacity-type"
              operator: In
              values: ["spot", "on-demand"]

            # x86 instance families:
            # m6i/m7i = general purpose
            # c6i/c7i = compute optimised
            # t3       = burstable (good for dev)
            - key: "node.kubernetes.io/instance-type"
              operator: In
              values:
                - t3.medium
                - t3.large
                - m6i.large
                - m6i.xlarge
                - m7i.large
                - m7i.xlarge
                - c6i.large
                - c6i.xlarge
                - c7i.large
                - c7i.xlarge

            - key: "topology.kubernetes.io/zone"
              operator: In
              values: ${jsonencode(local.azs)}

      disruption:
        consolidationPolicy: WhenEmptyOrUnderutilized
        consolidateAfter: 30s

      limits:
        cpu: "${var.karpenter_cpu_limit}"
        memory: ${var.karpenter_memory_limit}
  YAML

  depends_on = [kubectl_manifest.karpenter_node_class_x86]
}
