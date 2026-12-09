# -----------------------------------------------------------------------------
# WordPress database: RDS MySQL in the private subnets
#   - storage encrypted with the platform's RDS key
#   - SSL required for every connection (parameter group)
#   - password generated here and stored only in Secrets Manager (platform's
#     secrets key). Write-only arguments keep it out of the Terraform state.
# -----------------------------------------------------------------------------

locals {
  db_name     = "wordpress"
  db_username = "wpadmin"
}

resource "aws_db_subnet_group" "this" {
  name        = "${local.name_prefix}-db"
  description = "Private subnets of the WordPress database"
  subnet_ids  = local.private_subnet_ids
}

resource "aws_db_parameter_group" "mysql" {
  name        = "${local.name_prefix}-mysql84"
  family      = "mysql8.4"
  description = "WordPress MySQL: SSL connections only"

  parameter {
    name  = "require_secure_transport"
    value = "1"
  }
}

# New value on every run, but only sent to AWS when db_password_version changes.
ephemeral "random_password" "db" {
  length           = 32
  override_special = "!#%^*-_=+"
}

resource "aws_secretsmanager_secret" "db" {
  name        = "${local.name_prefix}-db-credentials"
  description = "WordPress database user and password"
  kms_key_id  = local.secrets_kms_key_arn

  # Allow destroy + recreate under the same name (dev/prod destroy workflow).
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "db" {
  secret_id = aws_secretsmanager_secret.db.id
  secret_string_wo = jsonencode({
    username = local.db_username
    password = ephemeral.random_password.db.result
  })
  secret_string_wo_version = var.db_password_version
}

resource "aws_db_instance" "this" {
  identifier     = "${local.name_prefix}-db"
  engine         = "mysql"
  engine_version = "8.4"
  instance_class = var.db_instance_class
  multi_az       = var.db_multi_az

  db_name             = local.db_name
  username            = local.db_username
  password_wo         = ephemeral.random_password.db.result
  password_wo_version = var.db_password_version

  allocated_storage = var.db_allocated_storage
  storage_type      = "gp3"
  storage_encrypted = true
  kms_key_id        = local.rds_kms_key_arn

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.rds.id]
  parameter_group_name   = aws_db_parameter_group.mysql.name
  publicly_accessible    = false

  backup_retention_period   = var.db_backup_retention_days
  skip_final_snapshot       = var.db_skip_final_snapshot
  final_snapshot_identifier = var.db_skip_final_snapshot ? null : "${local.name_prefix}-db-final"
  copy_tags_to_snapshot     = true

  auto_minor_version_upgrade = true
  apply_immediately          = true
}
