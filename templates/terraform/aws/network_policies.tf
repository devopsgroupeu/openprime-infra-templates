# @section services.eks.networkPolicyEnabled begin | displayName=Enable baseline NetworkPolicies (needs Intra Subnets) | default=false
## Renders the baseline NetworkPolicies into argocd/support-resources/, where the
## support-resources ArgoCD Application picks them up. Rendered from Terraform
## rather than shipped as static YAML because admitting the EKS control plane
## needs the intra subnet CIDRs, which are only known here.
##
## kube-system is deliberately left out. It carries coredns, kube-proxy, aws-node
## and the CSI drivers, and a default-deny there takes the cluster down rather
## than hardening it.
resource "local_file" "network_policies" {
  content = templatefile(
    "${path.module}/../../argocd/support-resources/network-policies.yaml.tftpl",
    {
      ## Only the intra subnets: they hold the EKS control-plane ENIs and no pods.
      ## The private subnets would admit every pod in the VPC, see the precondition.
      control_plane_cidrs = module.vpc.intra_subnets_cidr_blocks
      ## Grafana sits behind the internal ALB, which lives in the private subnets and
      ## targets pod IPs directly. Empty when there is no Grafana ingress.
      grafana_alb_cidrs = local.ingress_domain_set && try(local.helm_chart_selections["prometheusStack"]["enabled"], false) ? module.vpc.private_subnets_cidr_blocks : []

      ## A policy for a namespace whose chart is off protects nothing and fails the
      ## support-resources sync, because that namespace does not exist.
      cert_manager_enabled = try(local.helm_chart_selections["certManager"]["enabled"], false)
      external_dns_enabled = try(local.helm_chart_selections["externalDns"]["enabled"], false)
      monitoring_enabled = anytrue([
        for chart in ["prometheusStack", "promtail", "loki", "tempo"] :
        try(local.helm_chart_selections[chart]["enabled"], false)
      ])
    }
  )
  filename = trimsuffix("${path.module}/../../argocd/support-resources/network-policies.yaml.tftpl", ".tftpl")

  lifecycle {
    precondition {
      condition     = length(module.vpc.intra_subnets_cidr_blocks) > 0
      error_message = "Baseline NetworkPolicies need intra subnets (Intra Subnets in the VPC settings). Without them the EKS control plane shares the private subnets with every pod, so admitting it would admit the whole VPC."
    }
  }
}
# @section services.eks.networkPolicyEnabled end
