# -----------------------------------------------------------------------------
# Shared files: EFS for WordPress's wp-content (uploads, plugins, themes), so
# every server in the Auto Scaling group sees the same files.
#   - encrypted at rest with the platform's EFS key
#   - one mount target per private subnet (servers mount the one in their AZ)
#   - file system policy refuses connections without TLS
# -----------------------------------------------------------------------------

resource "aws_efs_file_system" "wp_content" {
  creation_token = "${local.name_prefix}-wp-content"
  encrypted      = true
  kms_key_id     = local.efs_kms_key_arn

  # Files not read for 30 days move to the cheaper Infrequent Access class and
  # come back on first access.
  lifecycle_policy {
    transition_to_ia = "AFTER_30_DAYS"
  }

  lifecycle_policy {
    transition_to_primary_storage_class = "AFTER_1_ACCESS"
  }

  tags = {
    Name = "${local.name_prefix}-wp-content"
  }
}

resource "aws_efs_mount_target" "wp_content" {
  for_each = toset(local.private_subnet_ids)

  file_system_id  = aws_efs_file_system.wp_content.id
  subnet_id       = each.value
  security_groups = [aws_security_group.efs.id]
}

data "aws_iam_policy_document" "efs" {
  statement {
    sid       = "DenyWithoutTls"
    effect    = "Deny"
    actions   = ["*"]
    resources = [aws_efs_file_system.wp_content.arn]

    principals {
      type        = "AWS"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }

  # Without an allow, the policy would block all NFS clients; access stays
  # limited by the security group (servers only).
  statement {
    sid = "AllowMountFromVpc"
    actions = [
      "elasticfilesystem:ClientMount",
      "elasticfilesystem:ClientWrite",
    ]
    resources = [aws_efs_file_system.wp_content.arn]

    principals {
      type        = "AWS"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "elasticfilesystem:AccessedViaMountTarget"
      values   = ["true"]
    }
  }
}

resource "aws_efs_file_system_policy" "wp_content" {
  file_system_id = aws_efs_file_system.wp_content.id
  policy         = data.aws_iam_policy_document.efs.json
}
