# @section services.opensearch.enabled begin
locals {
  ## A domain spans one, two or three AZs, with one private subnet in each.
  opensearch_zone_count = min(var.az_count, 3)
}

module "opensearch" {
  source  = "terraform-aws-modules/opensearch/aws"
  version = "~> 2.11"

  domain_name          = var.opensearch_domain_name
  engine_version       = var.opensearch_version
  create_access_policy = var.opensearch_create_access_policy
  ip_address_type      = "ipv4"

  vpc_options = {
    subnet_ids = slice(module.vpc.private_subnets, 0, min(local.opensearch_zone_count, length(module.vpc.private_subnets)))
  }

  security_group_rules = {
    for index, cidr in module.vpc.private_subnets_cidr_blocks : "ingress-https-from-private-${index}" => {
      type        = "ingress"
      description = "HTTPS from the private subnets"
      from_port   = 443
      to_port     = 443
      ip_protocol = "tcp"
      cidr_ipv4   = cidr
    }
  }

  access_policy_statements = length(var.opensearch_allowed_principal_arns) > 0 ? {
    app = {
      effect     = "Allow"
      actions    = ["es:ESHttp*"]
      principals = [{ type = "AWS", identifiers = var.opensearch_allowed_principal_arns }]
    }
  } : {}

  cluster_config = {
    instance_count           = var.opensearch_instance_count
    instance_type            = var.opensearch_instance_type
    dedicated_master_enabled = var.opensearch_dedicated_master_enabled
    dedicated_master_type    = var.opensearch_dedicated_master_enabled ? var.opensearch_dedicated_master_type : null
    dedicated_master_count   = var.opensearch_dedicated_master_enabled ? var.opensearch_dedicated_master_count : null
    zone_awareness_enabled   = local.opensearch_zone_count > 1
    zone_awareness_config    = { availability_zone_count = local.opensearch_zone_count }
  }

  ebs_options = {
    ebs_enabled = var.opensearch_ebs_enabled
    volume_type = var.opensearch_ebs_volume_type
    volume_size = var.opensearch_ebs_volume_size
  }

  encrypt_at_rest = {
    enabled = true
  }

  node_to_node_encryption = {
    enabled = var.opensearch_node_to_node_encryption
  }

  advanced_options = {
    "rest.action.multi.allow_explicit_index" = var.opensearch_allow_explicit_index
  }

  domain_endpoint_options = {
    custom_endpoint_enabled         = var.opensearch_custom_endpoint_enabled
    custom_endpoint                 = var.opensearch_custom_endpoint
    custom_endpoint_certificate_arn = var.opensearch_acm_certificate_arn
    enforce_https                   = var.opensearch_enforce_https
    tls_security_policy             = var.opensearch_tls_security_policy
  }

  advanced_security_options = {
    enabled                        = var.opensearch_advanced_security_enabled
    internal_user_database_enabled = var.opensearch_internal_user_database_enabled
    master_user_options = {
      master_user_name     = var.opensearch_master_user_name
      master_user_password = var.opensearch_master_user_password != "" ? var.opensearch_master_user_password : random_password.opensearch_master_user_password.result
    }
  }
}

resource "random_password" "opensearch_master_user_password" {
  length = 16

  min_lower   = 1
  min_upper   = 1
  min_numeric = 1
  min_special = 1

  lifecycle {
    precondition {
      condition     = length(module.vpc.private_subnets) > 0
      error_message = "OpenSearch runs in the private subnets. Turn on Private Subnets in the VPC settings."
    }
    precondition {
      condition     = var.opensearch_instance_count % local.opensearch_zone_count == 0
      error_message = "OpenSearch instance count must be a multiple of the number of availability zones it uses (min(az_count, 3))."
    }
  }
}
# @section services.opensearch.enabled end
