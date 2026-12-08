# -----------------------------------------------------------------------------
# <domain_name> (dev.vilina.c-loud.am / vilina.c-loud.am) -> ALB
# -----------------------------------------------------------------------------

resource "aws_route53_record" "site" {
  zone_id = local.dns_zone_id
  name    = local.domain_name
  type    = "A"

  alias {
    name                   = aws_lb.this.dns_name
    zone_id                = aws_lb.this.zone_id
    evaluate_target_health = true
  }
}
