resource "helm_release" "argocd" {
  namespace        = "argocd"
  name             = "argocd"
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = "9.5.11"
  create_namespace = true
  timeout          = 900

  # The ingress block is only emitted when the customer gave a domain. Publishing
  # argocd.openprime.io into a customer account meant the ALB controller looked for
  # an ACM certificate for a domain they do not own, found none, and never created
  # the load balancer - so the ArgoCD UI had no address at all (OP-244).
  set = concat([
    {
      name  = "configs.params.server\\.insecure"
      value = true
    },
    ], var.ingress_domain == "" ? [] : [
    {
      name  = "global.domain"
      value = "argocd.${var.ingress_domain}"
    },
    {
      # Deliberately left ON. Disabling it was the right call on this branch, where
      # global.domain is still hardcoded to argocd.openprime.io and the ALB controller
      # therefore hunts for an ACM cert the customer does not own. OP-244 fixed that
      # cause on main instead - the whole block is now emitted only when the customer
      # supplied a domain - so on merge a `false` here silently reinstates the exact
      # outcome OP-244 shipped to remove: a customer gives a domain and still gets no
      # ArgoCD ingress. git merges the line without a conflict; only the meaning moved.
      name  = "server.ingress.enabled"
      value = true
    },
    {
      name  = "server.ingress.controller"
      value = "aws"
    },
    {
      name  = "server.ingress.ingressClassName"
      value = "alb"
    },
    {
      # ArgoCD is an admin plane with cluster-wide write access. It defaults to an
      # internal ALB; reaching it means VPN, bastion or a deliberate override.
      name  = "server.ingress.annotations.alb\\.ingress\\.kubernetes\\.io/scheme"
      value = "internal"
    },
    {
      name  = "server.ingress.annotations.alb\\.ingress\\.kubernetes\\.io/target-type"
      value = "ip"
    },
    {
      name  = "server.ingress.annotations.alb\\.ingress\\.kubernetes\\.io/backend-protocol"
      value = "HTTP"
    },
    {
      name  = "server.ingress.annotations.alb\\.ingress\\.kubernetes\\.io/listen-ports"
      value = "[{\"HTTPS\":443}]"
    },
    {
      name  = "server.ingress.annotations.alb\\.ingress\\.kubernetes\\.io/ssl-redirect"
      value = "443"
    },
    {
      name  = "server.ingress.annotations.alb\\.ingress\\.kubernetes\\.io/group\\.name"
      value = "essential"
    },
    {
      name  = "server.ingress.aws.serviceType"
      value = "ClusterIP"
    },
    {
      name  = "server.ingress.aws.backendProtocolVersion"
      value = "GRPC"
    },
    {
      name  = "configs.cm.url"
      value = "https://argocd.${var.ingress_domain}"
    },
    ], [
    # ACM Certificate
    # {
    #   name  = "server.ingress.annotations.alb\\.ingress\\.kubernetes\\.io/certificate-arn"
    #   value = module.wildcard_cert.acm_certificate_arn
    # },
    # HA setup
    # {
    #   name  = "redis-ha.enabled"
    #   value = true
    # },
    # {
    #   name  = "controller.replicas"
    #   value = 1
    # },
    # {
    #   name  = "server.replicas"
    #   value = 2
    # },
    # {
    #   name  = "repoServer.replicas"
    #   value = 2
    # },
    # {
    #   name  = "applicationSet.replicas"
    #   value = 2
    # },
  ])
}

# Git repository credentials — Applications depend on this so that
# during `terraform destroy` the secret is removed AFTER ArgoCD has
# finished finalizing (cleaning up child resources via the repo).
resource "kubectl_manifest" "repo_secret" {
  yaml_body = yamlencode({
    apiVersion = "v1"
    kind       = "Secret"
    metadata = {
      name      = "argocd-repo"
      namespace = "argocd"
      labels = {
        "argocd.argoproj.io/secret-type" = "repository"
      }
    }
    stringData = {
      type          = "git"
      name          = "github"
      project       = "default"
      url           = var.git_repo_url
      sshPrivateKey = var.git_repo_ssh_key
    }
  })

  wait = true

  depends_on = [helm_release.argocd]
}

# ArgoCD Applications — all depend on repo_secret so that during
# destroy, Terraform deletes Applications first (triggering ArgoCD
# finalizer cleanup with SSH key still available), then removes
# the repo secret, then the ArgoCD helm release.

# Using 'gavinbunney/kubectl' instead of official Kubernetes provider
# to allow applying manifest without checking for CRDs during plan.
# @section services.eks.exampleAppsEnabled begin | displayName=Deploy example applications | default=false
resource "kubectl_manifest" "example_apps" {
  yaml_body = yamlencode({
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name      = "example-apps"
      namespace = "argocd"
      finalizers = [
        "resources-finalizer.argocd.argoproj.io"
      ]
      annotations = {
        "argocd.argoproj.io/sync-wave" = "3"
      }
    }
    spec = {
      project = "default"
      source = {
        repoURL        = var.git_repo_url
        targetRevision = var.git_target_revision
        path           = "argocd/example-apps"
        directory = {
          recurse = true
        }
      }
      destination = {
        name      = "in-cluster"
        namespace = "argocd"
      }
      syncPolicy = {
        automated = {
          prune    = true
          selfHeal = true
        }
        syncOptions = [
          "CreateNamespace=true"
        ]
      }
    }
  })

  wait = true

  depends_on = [kubectl_manifest.app_of_apps]
}
# @section services.eks.exampleAppsEnabled end

resource "kubectl_manifest" "support_resources" {
  yaml_body = yamlencode({
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name      = "support-resources"
      namespace = "argocd"
      finalizers = [
        "resources-finalizer.argocd.argoproj.io"
      ]
      annotations = {
        "argocd.argoproj.io/sync-wave" = "3"
      }
    }
    spec = {
      project = "default"
      source = {
        repoURL        = var.git_repo_url
        targetRevision = var.git_target_revision
        path           = "argocd/support-resources"
        directory = {
          recurse = true
        }
      }
      destination = {
        name      = "in-cluster"
        namespace = "argocd"
      }
      syncPolicy = {
        automated = {
          prune    = true
          selfHeal = true
        }
        syncOptions = [
          "CreateNamespace=true"
        ]
      }
    }
  })

  wait = true

  depends_on = [
    kubectl_manifest.repo_secret,
    # @section services.eks.karpenterEnabled begin
    helm_release.karpenter,
    # @section services.eks.karpenterEnabled end
  ]
}

resource "kubectl_manifest" "app_of_apps" {
  yaml_body = yamlencode({
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name      = "app-of-apps"
      namespace = "argocd"
      finalizers = [
        "resources-finalizer.argocd.argoproj.io"
      ]
    }
    spec = {
      project = "default"
      source = {
        repoURL        = var.git_repo_url
        path           = "argocd/charts/internal/app-of-apps"
        targetRevision = var.git_target_revision
        helm = {
          valueFiles = [
            "$values/argocd/applications.yaml"
          ]
        }
      }
      destination = {
        name      = "in-cluster"
        namespace = "argocd"
      }
      syncPolicy = {
        automated = {
          prune    = true
          selfHeal = true
        }
        syncOptions = [
          "CreateNamespace=true",
          "PruneLast=true",
          "PrunePropagationPolicy=foreground",
        ]
      }
    }
  })

  wait = true

  depends_on = [
    kubectl_manifest.repo_secret,
    kubectl_manifest.support_resources,
  ]
}
