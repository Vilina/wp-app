# -----------------------------------------------------------------------------
# General
# -----------------------------------------------------------------------------

variable "environment" {
  description = "Environment name. Used as the prefix of every resource name, e.g. dev-wp-alb."
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be \"dev\" or \"prod\"."
  }
}

variable "aws_region" {
  description = "AWS region of the environment. Must match the platform's region. Set in config/<env>.tfvars."
  type        = string
}

variable "project_name" {
  description = "Short project name used in resource names (<environment>-<project_name>-<resource>)."
  type        = string
  default     = "wp"
}

variable "tags" {
  description = "Additional tags applied to all AWS resources through the provider."
  type        = map(string)
  default     = {}
}

# -----------------------------------------------------------------------------
# Platform (wp-platform-infra)
# -----------------------------------------------------------------------------

variable "platform_ssm_prefix" {
  description = "Prefix of the platform's SSM exports; the environment is appended (/platform/<env>/...)."
  type        = string
  default     = "/platform"
}

# -----------------------------------------------------------------------------
# Compute
# -----------------------------------------------------------------------------

variable "instance_type" {
  description = "EC2 instance type of the WordPress servers."
  type        = string
}

variable "asg_min_size" {
  description = "Minimum number of WordPress servers in the Auto Scaling group."
  type        = number
}

variable "asg_max_size" {
  description = "Maximum number of WordPress servers in the Auto Scaling group."
  type        = number

  validation {
    condition     = var.asg_max_size >= var.asg_min_size
    error_message = "asg_max_size must be at least asg_min_size."
  }
}

variable "asg_cpu_target" {
  description = "Average CPU utilisation (%) the Auto Scaling group keeps by adding or removing servers."
  type        = number
  default     = 60
}

variable "ami_name_pattern" {
  description = "Name filter for the golden AMI built by packer/; the newest matching image owned by this account is used."
  type        = string
  default     = "wp-golden-*"
}

# -----------------------------------------------------------------------------
# Database
# -----------------------------------------------------------------------------

variable "db_instance_class" {
  description = "RDS instance class of the WordPress database."
  type        = string
}

variable "db_multi_az" {
  description = "Keep a standby copy of the database in a second availability zone."
  type        = bool
}

variable "db_allocated_storage" {
  description = "Database storage in GiB."
  type        = number
  default     = 20
}

variable "db_backup_retention_days" {
  description = "Days of automated database backups (0 turns them off)."
  type        = number
}

variable "db_skip_final_snapshot" {
  description = "Delete the database without a final snapshot on destroy. Keep false where the data matters."
  type        = bool
}

variable "db_password_version" {
  description = "Increase by one to generate a new database password on the next apply."
  type        = number
  default     = 1
}

# -----------------------------------------------------------------------------
# WordPress
# -----------------------------------------------------------------------------

variable "wp_site_title" {
  description = "Site title set when WordPress is installed."
  type        = string
  default     = "WordPress on AWS"
}

variable "wp_admin_email" {
  description = "E-mail of the first administrator. Null means admin@<domain_name>."
  type        = string
  default     = null
}

variable "wp_secrets_version" {
  description = "Increase by one to generate new WordPress salts and admin password secrets on the next apply (salts log everyone out; the admin password only matters before the first install)."
  type        = number
  default     = 1
}
