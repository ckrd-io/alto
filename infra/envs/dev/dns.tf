resource "aws_route53_record" "dev" {
  zone_id = var.route53_zone_id
  name    = "dev.ckrd.io"
  type    = "A"

  alias {
    name                   = aws_cloudfront_distribution.dev.domain_name
    zone_id                = aws_cloudfront_distribution.dev.hosted_zone_id
    evaluate_target_health = false
  }
}

resource "aws_route53_record" "grafana" {
  zone_id = var.route53_zone_id
  name    = "grafana.dev.ckrd.io"
  type    = "A"

  alias {
    name                   = aws_lb.main.dns_name
    zone_id                = aws_lb.main.zone_id
    evaluate_target_health = true
  }
}

resource "aws_route53_zone" "private" {
  name = "alto.internal"
  vpc {
    vpc_id = module.network_us_east_1.vpc_id
  }
}

resource "aws_route53_vpc_association_authorization" "us_east_2" {
  vpc_id  = module.network_us_east_2.vpc_id
  zone_id = aws_route53_zone.private.zone_id
}

resource "aws_route53_vpc_association_authorization" "us_west_1" {
  vpc_id  = module.network_us_west_1.vpc_id
  zone_id = aws_route53_zone.private.zone_id
}

resource "aws_route53_vpc_association_authorization" "us_west_2" {
  vpc_id  = module.network_us_west_2.vpc_id
  zone_id = aws_route53_zone.private.zone_id
}

resource "aws_route53_zone_association" "us_east_2" {
  provider = aws.us_east_2
  vpc_id   = aws_route53_vpc_association_authorization.us_east_2.vpc_id
  zone_id  = aws_route53_vpc_association_authorization.us_east_2.zone_id
}

resource "aws_route53_zone_association" "us_west_1" {
  provider = aws.us_west_1
  vpc_id   = aws_route53_vpc_association_authorization.us_west_1.vpc_id
  zone_id  = aws_route53_vpc_association_authorization.us_west_1.zone_id
}

resource "aws_route53_zone_association" "us_west_2" {
  provider = aws.us_west_2
  vpc_id   = aws_route53_vpc_association_authorization.us_west_2.vpc_id
  zone_id  = aws_route53_vpc_association_authorization.us_west_2.zone_id
}

resource "aws_route53_record" "indexer" {
  zone_id = aws_route53_zone.private.zone_id
  name    = "indexer"
  type    = "A"
  ttl     = 30
  records = [local.indexer_ip]
}
