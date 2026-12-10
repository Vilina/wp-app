# -----------------------------------------------------------------------------
# WordPress configuration the servers read at boot (templates/user-data.sh.tftpl)
#   - <name_prefix>-wp-salts: the 8 WordPress keys/salts. Must be the same on
#     every server, or logins break when the ALB switches servers.
#   - <name_prefix>-wp-admin: the first administrator account, created by the
#     first server that boots (so nobody can claim the site via install.php).
# Values are generated here and stored only in Secrets Manager (write-only).
# The servers' role (wp-platform-infra bootstrap) may read secrets <name_prefix>-*.
# -----------------------------------------------------------------------------

locals {
  wp_salt_names = [
    "AUTH_KEY", "SECURE_AUTH_KEY", "LOGGED_IN_KEY", "NONCE_KEY",
    "AUTH_SALT", "SECURE_AUTH_SALT", "LOGGED_IN_SALT", "NONCE_SALT",
  ]

  wp_admin_username = "siteadmin"
  wp_admin_email    = coalesce(var.wp_admin_email, "admin@${local.domain_name}")
}

# No ' or \ so the values can sit in PHP single-quoted strings.
ephemeral "random_password" "wp_salt" {
  for_each = toset(local.wp_salt_names)

  length           = 64
  override_special = "!#%^*-_=+()[]{}<>~;:,.|@"
}

ephemeral "random_password" "wp_admin" {
  length           = 24
  override_special = "!#%^*-_=+"
}

resource "aws_secretsmanager_secret" "wp_salts" {
  name                    = "${local.name_prefix}-wp-salts"
  description             = "WordPress authentication keys and salts"
  kms_key_id              = local.secrets_kms_key_arn
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "wp_salts" {
  secret_id                = aws_secretsmanager_secret.wp_salts.id
  secret_string_wo         = jsonencode({ for name in local.wp_salt_names : name => ephemeral.random_password.wp_salt[name].result })
  secret_string_wo_version = var.wp_secrets_version
}

resource "aws_secretsmanager_secret" "wp_admin" {
  name                    = "${local.name_prefix}-wp-admin"
  description             = "First WordPress administrator (used only when the site is installed)"
  kms_key_id              = local.secrets_kms_key_arn
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "wp_admin" {
  secret_id = aws_secretsmanager_secret.wp_admin.id
  secret_string_wo = jsonencode({
    username = local.wp_admin_username
    password = ephemeral.random_password.wp_admin.result
    email    = local.wp_admin_email
  })
  secret_string_wo_version = var.wp_secrets_version
}

# Created in wp-platform-infra/bootstrap (the dev deploy role can't create IAM roles).
data "aws_iam_instance_profile" "web" {
  name = "${local.name_prefix}-ec2"
}

locals {
  user_data = templatefile("${path.module}/templates/user-data.sh.tftpl", {
    aws_region       = var.aws_region
    efs_id           = aws_efs_file_system.wp_content.id
    access_point_id  = aws_efs_access_point.wp_content.id
    db_host          = aws_db_instance.this.address
    db_name          = local.db_name
    db_secret_arn    = aws_secretsmanager_secret.db.arn
    salts_secret_arn = aws_secretsmanager_secret.wp_salts.arn
    admin_secret_arn = aws_secretsmanager_secret.wp_admin.arn
    site_url         = "https://${local.domain_name}"
    site_title       = var.wp_site_title
  })
}
