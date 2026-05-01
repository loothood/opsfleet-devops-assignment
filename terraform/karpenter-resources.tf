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
        cpu: "100"
        memory: 200Gi
  YAML

  depends_on = [kubectl_manifest.karpenter_node_class]
}
