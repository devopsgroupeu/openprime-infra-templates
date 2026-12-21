# @section services.eks.helmCharts.prometheusStack.enabled begin
## Grafana reads its admin login from this Secret (admin.existingSecret in
## argocd/values/kube-prometheus-stack.yaml.tftpl). The password lives in Secrets
## Manager (aws root, monitoring.tf). The namespace is created here because the
## Secret has to exist before Argo CD deploys Grafana; Argo CD's
## CreateNamespace=true then uses the existing namespace.
data "aws_secretsmanager_secret_version" "grafana_admin" {
  secret_id = data.terraform_remote_state.aws.outputs.grafana_admin_secret_arn
}

resource "kubernetes_namespace_v1" "monitoring" {
  metadata {
    name = "monitoring"
  }
}

resource "kubernetes_secret_v1" "grafana_admin" {
  metadata {
    name      = "grafana-admin"
    namespace = kubernetes_namespace_v1.monitoring.metadata[0].name
  }

  data = {
    "admin-user"     = "admin"
    "admin-password" = data.aws_secretsmanager_secret_version.grafana_admin.secret_string
  }
}
# @section services.eks.helmCharts.prometheusStack.enabled end
