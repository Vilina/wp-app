output "environment" {
  description = "Environment this state belongs to."
  value       = var.environment
}

output "platform_vpc_id" {
  description = "VPC read from the platform's SSM exports."
  value       = local.vpc_id
}

output "platform_subnet_counts" {
  description = "Number of public and private subnets read from the platform's SSM exports."
  value = {
    public  = length(local.public_subnet_ids)
    private = length(local.private_subnet_ids)
  }
}

output "platform_certificate_arn" {
  description = "ACM certificate read from the platform's SSM exports."
  value       = local.certificate_arn
}

output "alb_dns_name" {
  description = "DNS name of the load balancer."
  value       = aws_lb.this.dns_name
}

output "url" {
  description = "Public URL of the site."
  value       = "https://${aws_route53_record.site.fqdn}"
}

output "ami_id" {
  description = "Golden AMI the launch template uses."
  value       = data.aws_ami.wordpress.id
}

output "db_endpoint" {
  description = "Database host name for wp-config.php."
  value       = aws_db_instance.this.address
}

output "db_secret_arn" {
  description = "Secrets Manager secret with the database user and password."
  value       = aws_secretsmanager_secret.db.arn
}

output "efs_id" {
  description = "EFS file system for wp-content."
  value       = aws_efs_file_system.wp_content.id
}

output "wp_admin_secret_arn" {
  description = "Secrets Manager secret with the first WordPress administrator's login."
  value       = aws_secretsmanager_secret.wp_admin.arn
}
