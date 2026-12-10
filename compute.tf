# -----------------------------------------------------------------------------
# WordPress servers: golden AMI (packer/) -> launch template -> Auto Scaling group
# in the private subnets, registered in the ALB target group, scaling on CPU.
# -----------------------------------------------------------------------------

# Newest golden AMI; building a new one and applying rolls it out (instance refresh).
data "aws_ami" "wordpress" {
  owners      = ["self"]
  most_recent = true

  filter {
    name   = "name"
    values = [var.ami_name_pattern]
  }
}

# The provider's default tags (Environment, Project, ...), for things it doesn't tag itself.
data "aws_default_tags" "current" {}

resource "aws_launch_template" "web" {
  name                   = "${local.name_prefix}-web"
  image_id               = data.aws_ami.wordpress.id
  instance_type          = var.instance_type
  vpc_security_group_ids = [aws_security_group.ec2.id]
  update_default_version = true

  # Role from wp-platform-infra/bootstrap: read <name_prefix>-* secrets, SSM Session Manager.
  iam_instance_profile {
    arn = data.aws_iam_instance_profile.web.arn
  }

  # Mounts EFS, writes wp-config.php, installs WordPress on first boot.
  user_data = base64encode(local.user_data)

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required" # IMDSv2 only
    http_put_response_hop_limit = 1
  }

  block_device_mappings {
    device_name = "/dev/xvda"

    ebs {
      volume_size           = 8
      volume_type           = "gp3"
      encrypted             = true
      kms_key_id            = local.ebs_kms_key_arn
      delete_on_termination = true
    }
  }

  # Instances, disks and network interfaces launched by the ASG don't get the
  # provider's default tags; the dev deploy role only allows Environment=dev ones.
  dynamic "tag_specifications" {
    for_each = ["instance", "volume", "network-interface"]

    content {
      resource_type = tag_specifications.value
      tags          = merge(data.aws_default_tags.current.tags, { Name = "${local.name_prefix}-web" })
    }
  }

  # The boot script reads these secrets by ARN; nothing else references the
  # versions, so make sure the values exist before any server can start.
  depends_on = [
    aws_secretsmanager_secret_version.db,
    aws_secretsmanager_secret_version.wp_salts,
    aws_secretsmanager_secret_version.wp_admin,
  ]
}

resource "aws_autoscaling_group" "web" {
  name                = "${local.name_prefix}-web"
  vpc_zone_identifier = local.private_subnet_ids
  min_size            = var.asg_min_size
  max_size            = var.asg_max_size
  target_group_arns   = [aws_lb_target_group.web.arn]

  # Replace servers the ALB reports unhealthy, not only stopped ones.
  health_check_type         = "ELB"
  health_check_grace_period = 120

  launch_template {
    id      = aws_launch_template.web.id
    version = aws_launch_template.web.latest_version
  }

  # A new launch template version (new AMI, type, ...) replaces servers gradually.
  instance_refresh {
    strategy = "Rolling"

    preferences {
      min_healthy_percentage = 50
    }
  }

  # The ASG itself isn't covered by default_tags.
  dynamic "tag" {
    for_each = merge(data.aws_default_tags.current.tags, { Name = "${local.name_prefix}-web" })

    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = false # instances get their tags from the launch template
    }
  }

  # Scaling changes the running count; don't reset it on every apply.
  lifecycle {
    ignore_changes = [desired_capacity]
  }
}

resource "aws_autoscaling_policy" "cpu" {
  name                   = "${local.name_prefix}-cpu-target"
  autoscaling_group_name = aws_autoscaling_group.web.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }

    target_value = var.asg_cpu_target
  }
}
