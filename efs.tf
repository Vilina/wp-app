# -----------------------------------------------------------------------------
# Shared files: EFS for WordPress's wp-content (uploads, plugins, themes), so
# every server in the Auto Scaling group sees the same files.
#   - encrypted at rest with the platform's EFS key
#   - one mount target per private subnet (servers mount the one in their AZ)
#   - servers mount through an access point that runs every file operation as
#     apache (uid/gid 48), so root on a server never has root on EFS
#   - file system policy: TLS only, access point only, and no allow of its own;
#     a client gets in only with an IAM allow, i.e. the server role
#     (<name_prefix>-ec2 from wp-platform-infra/bootstrap; mount option iam)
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

resource "aws_efs_access_point" "wp_content" {
  file_system_id = aws_efs_file_system.wp_content.id

  # Every operation through the access point runs as apache.
  posix_user {
    uid = 48
    gid = 48
  }

  # EFS creates /wp-content on first use, owned by apache.
  root_directory {
    path = "/wp-content"

    creation_info {
      owner_uid   = 48
      owner_gid   = 48
      permissions = "755"
    }
  }

  tags = {
    Name = "${local.name_prefix}-wp-content"
  }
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

  # Mounting the file system directly (not through the access point) is refused.
  statement {
    sid    = "DenyWithoutAccessPoint"
    effect = "Deny"
    actions = [
      "elasticfilesystem:ClientMount",
      "elasticfilesystem:ClientWrite",
      "elasticfilesystem:ClientRootAccess",
    ]
    resources = [aws_efs_file_system.wp_content.arn]

    principals {
      type        = "AWS"
      identifiers = ["*"]
    }

    condition {
      test     = "StringNotEquals"
      variable = "elasticfilesystem:AccessPointArn"
      values   = [aws_efs_access_point.wp_content.arn]
    }
  }

  # No allow statement on purpose: anonymous clients are refused, and only
  # principals with an IAM allow (the server role) can mount.
}

resource "aws_efs_file_system_policy" "wp_content" {
  file_system_id = aws_efs_file_system.wp_content.id
  policy         = data.aws_iam_policy_document.efs.json
}
