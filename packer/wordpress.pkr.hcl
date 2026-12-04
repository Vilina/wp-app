# -----------------------------------------------------------------------------
# Golden AMI for the WordPress instances: Amazon Linux 2023 with Apache, PHP,
# the EFS mount helper and WordPress already installed. At boot, user data only
# has to mount EFS, read the database secret and write wp-config.php.
#
# Built from a laptop with your own AWS credentials. Run in this folder:
#   packer init .
#   packer validate .
#   packer build .
# -----------------------------------------------------------------------------

packer {
  required_version = ">= 1.11.0"

  required_plugins {
    amazon = {
      source  = "github.com/hashicorp/amazon"
      version = "~> 1.3"
    }
  }
}

variable "aws_region" {
  type        = string
  description = "Region the image is built and stored in. Must match the environments."
  default     = "eu-central-1"
}

variable "instance_type" {
  type        = string
  description = "Size of the temporary build instance."
  default     = "t3.micro"
}

variable "wordpress_version" {
  type    = string
  default = "7.1.5"
}

variable "wordpress_sha1" {
  type        = string
  description = "From https://wordpress.org/wordpress-<version>.tar.gz.sha1. Change it together with the version."
  default     = "f79cd80a8f8152edd88ef9be859ae765f2ec6c36"
}

locals {
  # wp-app finds the newest image by this prefix.
  ami_name = "wp-golden-${formatdate("YYYYMMDD-hhmm", timestamp())}"
}

locals {
  # Environment=dev lets the dev deploy role launch instances from this image.
  # The same image is used by prod.
  tags = {
    Name        = local.ami_name
    Project     = "wp"
    Environment = "dev"
    ManagedBy   = "Packer"
    Repository  = "wp-app"
  }
}

source "amazon-ebs" "wordpress" {
  region          = var.aws_region
  instance_type   = var.instance_type
  ami_name        = local.ami_name
  ami_description = "WordPress ${var.wordpress_version} on Amazon Linux 2023"

  # Newest standard Amazon Linux 2023 image published by Amazon.
  source_ami_filter {
    owners      = ["amazon"]
    most_recent = true

    filters = {
      name                = "al2023-ami-2023.*-x86_64"
      virtualization-type = "hvm"
      root-device-type    = "ebs"
    }
  }

  # Temporary instance in the default VPC. SSH is opened only to your own IP,
  # with a one-off key pair; Packer deletes both after the build.
  associate_public_ip_address               = true
  temporary_security_group_source_public_ip = true
  temporary_key_pair_type                   = "ed25519"
  ssh_username                              = "ec2-user"
  ssh_clear_authorized_keys                 = true

  # IMDSv2 only, on the build instance and on instances launched from the image.
  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }
  imds_support = "v2.0"

  # Not encrypted here: the image holds no data. The launch template encrypts
  # each instance's disk with the environment's own KMS key.
  launch_block_device_mappings {
    device_name           = "/dev/xvda"
    volume_size           = 8
    volume_type           = "gp3"
    delete_on_termination = true
  }

  run_tags        = local.tags
  run_volume_tags = local.tags
  snapshot_tags   = local.tags
  tags            = local.tags
}

build {
  sources = ["source.amazon-ebs.wordpress"]

  provisioner "shell" {
    script          = "${path.root}/install.sh"
    execute_command = "sudo env {{ .Vars }} bash '{{ .Path }}'"

    environment_vars = [
      "WORDPRESS_VERSION=${var.wordpress_version}",
      "WORDPRESS_SHA1=${var.wordpress_sha1}",
    ]
  }
}
