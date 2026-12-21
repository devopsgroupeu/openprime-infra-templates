# @section services.sns.enabled begin
locals {
  sns_create_kms_key = var.sns_enable_encryption && (var.sns_kms_key_id == null || var.sns_kms_key_id == "")
  sns_kms_key_id     = local.sns_create_kms_key ? one(aws_kms_key.sns[*].arn) : var.sns_kms_key_id
}

resource "aws_kms_key" "sns" {
  count = local.sns_create_kms_key ? 1 : 0

  description         = "${var.global_prefix}sns-${var.environment}"
  enable_key_rotation = true
  policy              = one(data.aws_iam_policy_document.sns_kms[*].json)

  tags = var.global_tags
}

data "aws_iam_policy_document" "sns_kms" {
  count = local.sns_create_kms_key ? 1 : 0

  statement {
    sid       = "EnableAccountAdministration"
    actions   = ["kms:*"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }

  statement {
    sid       = "AllowAwsServicesToPublish"
    actions   = ["kms:GenerateDataKey*", "kms:Decrypt"]
    resources = ["*"]

    principals {
      type        = "Service"
      identifiers = ["cloudwatch.amazonaws.com", "events.amazonaws.com"]
    }
  }
}

module "sns_topics" {
  source  = "terraform-aws-modules/sns/aws"
  version = "~> 7.1"

  for_each = toset(var.sns_topic_names)

  name         = "${var.global_prefix}-${each.value}-${var.environment}"
  display_name = each.value

  kms_master_key_id = var.sns_enable_encryption ? local.sns_kms_key_id : null

  delivery_policy = null
  subscriptions   = {}

  fifo_topic                  = var.sns_fifo_topics
  content_based_deduplication = var.sns_content_based_deduplication

  data_protection_policy = null

  tags = merge({
    Name = each.value
  }, var.global_tags)
}
# @section services.sns.enabled end
