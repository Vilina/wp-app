# -----------------------------------------------------------------------------
# Security groups
#   ALB: HTTP/HTTPS from the internet, forwards only to the servers on port 80.
#   EC2: port 80 only from the ALB; out on 443 for packages and AWS APIs (via NAT),
#        on 3306 to the database and on 2049 to EFS.
#   RDS: MySQL 3306 only from the servers.
#   EFS: NFS 2049 only from the servers.
# Rules are separate resources so groups can reference each other.
# -----------------------------------------------------------------------------

resource "aws_security_group" "alb" {
  name        = "${local.name_prefix}-alb"
  description = "WordPress ALB: HTTP/HTTPS from the internet"
  vpc_id      = local.vpc_id

  tags = {
    Name = "${local.name_prefix}-alb"
  }
}

resource "aws_security_group" "ec2" {
  name        = "${local.name_prefix}-ec2"
  description = "WordPress servers: HTTP from the ALB only"
  vpc_id      = local.vpc_id

  tags = {
    Name = "${local.name_prefix}-ec2"
  }
}

# The site is public on purpose.
# trivy:ignore:AWS-0107
resource "aws_vpc_security_group_ingress_rule" "alb_https" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTPS from the internet"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}

# Only redirects to HTTPS.
# trivy:ignore:AWS-0107
resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTP from the internet (redirected to HTTPS)"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_egress_rule" "alb_to_ec2" {
  security_group_id            = aws_security_group.alb.id
  description                  = "HTTP to the WordPress servers"
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.ec2.id
}

resource "aws_vpc_security_group_ingress_rule" "ec2_from_alb" {
  security_group_id            = aws_security_group.ec2.id
  description                  = "HTTP from the ALB"
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.alb.id
}

# Package updates, WordPress.org and AWS APIs; private subnets go out through NAT.
# trivy:ignore:AWS-0104
resource "aws_vpc_security_group_egress_rule" "ec2_https" {
  security_group_id = aws_security_group.ec2.id
  description       = "HTTPS to the internet via NAT"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_security_group" "rds" {
  name        = "${local.name_prefix}-rds"
  description = "WordPress database: MySQL from the servers only"
  vpc_id      = local.vpc_id

  tags = {
    Name = "${local.name_prefix}-rds"
  }
}

resource "aws_vpc_security_group_ingress_rule" "rds_from_ec2" {
  security_group_id            = aws_security_group.rds.id
  description                  = "MySQL from the WordPress servers"
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
  referenced_security_group_id = aws_security_group.ec2.id
}

resource "aws_vpc_security_group_egress_rule" "ec2_to_rds" {
  security_group_id            = aws_security_group.ec2.id
  description                  = "MySQL to the database"
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
  referenced_security_group_id = aws_security_group.rds.id
}

resource "aws_security_group" "efs" {
  name        = "${local.name_prefix}-efs"
  description = "WordPress shared files: NFS from the servers only"
  vpc_id      = local.vpc_id

  tags = {
    Name = "${local.name_prefix}-efs"
  }
}

resource "aws_vpc_security_group_ingress_rule" "efs_from_ec2" {
  security_group_id            = aws_security_group.efs.id
  description                  = "NFS from the WordPress servers"
  ip_protocol                  = "tcp"
  from_port                    = 2049
  to_port                      = 2049
  referenced_security_group_id = aws_security_group.ec2.id
}

resource "aws_vpc_security_group_egress_rule" "ec2_to_efs" {
  security_group_id            = aws_security_group.ec2.id
  description                  = "NFS to the shared file system"
  ip_protocol                  = "tcp"
  from_port                    = 2049
  to_port                      = 2049
  referenced_security_group_id = aws_security_group.efs.id
}
