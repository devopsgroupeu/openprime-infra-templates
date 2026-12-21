# @param gitRepository.url
git_repo_url = "git@github.com:devopsgroupeu/openprime-infra-templates.git"
# @param gitRepository.branch
git_target_revision = "main"
# @param domain
ingress_domain = ""

# -------------------------------------------------------------------
# ARGOCD
# -------------------------------------------------------------------

# Not wizard fields: the catalog the wizard reads is extracted from terraform/aws
# only, so these are set by editing this file in the generated repository.
# Run Argo CD with redundant replicas and Redis HA (needs at least 3 nodes).
argocd_ha_enabled = false
# OIDC issuer for Argo CD single sign-on, e.g. a Keycloak realm URL. Empty keeps the local admin login.
argocd_oidc_issuer = ""
# Public OIDC client (PKCE) registered for Argo CD.
argocd_oidc_client_id = ""
# SSO groups granted the Argo CD admin role. When set, the local admin login is disabled.
argocd_admin_groups = []
