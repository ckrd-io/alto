resource "aws_acm_certificate" "dev" {
  domain_name               = "dev.ckrd.io"
  subject_alternative_names = ["grafana.dev.ckrd.io"]
  validation_method         = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_lb" "main" {
  provider           = aws.us_east_1
  name               = "alto-dev"
  load_balancer_type = "application"
  security_groups    = [module.network_us_east_1.alb_sg_id]
  subnets            = module.network_us_east_1.alb_subnet_ids
  idle_timeout       = 120
  tags               = { Name = "alto-dev" }
}

resource "aws_lb_target_group" "indexer" {
  provider    = aws.us_east_1
  name        = "alto-dev-indexer"
  port        = 8080
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = module.network_us_east_1.vpc_id

  health_check {
    path    = "/health"
    matcher = "200"
  }
}

resource "aws_lb_target_group" "grafana" {
  provider    = aws.us_east_1
  name        = "alto-dev-grafana"
  port        = 3000
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = module.network_us_east_1.vpc_id

  health_check {
    path    = "/api/health"
    matcher = "200-399"
  }
}

resource "aws_lb_target_group_attachment" "indexer" {
  provider         = aws.us_east_1
  target_group_arn = aws_lb_target_group.indexer.arn
  target_id        = local.indexer_ip
  port             = 8080
}

resource "aws_lb_target_group_attachment" "grafana" {
  provider         = aws.us_east_1
  target_group_arn = aws_lb_target_group.grafana.arn
  target_id        = local.monitoring_ip
  port             = 3000
}

resource "aws_lb_listener" "http" {
  provider          = aws.us_east_1
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

resource "aws_lb_listener" "https" {
  provider          = aws.us_east_1
  load_balancer_arn = aws_lb.main.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate.dev.arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.indexer.arn
  }
}

resource "aws_lb_listener_rule" "api" {
  provider     = aws.us_east_1
  for_each     = local.alb_paths
  listener_arn = aws_lb_listener.https.arn
  priority     = each.value

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.indexer.arn
  }

  condition {
    path_pattern {
      values = [each.key]
    }
  }
}

resource "aws_lb_listener_rule" "grafana" {
  provider     = aws.us_east_1
  listener_arn = aws_lb_listener.https.arn
  priority     = 1

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.grafana.arn
  }

  condition {
    host_header {
      values = ["grafana.dev.ckrd.io"]
    }
  }
}

resource "aws_cloudfront_distribution" "dev" {
  enabled         = true
  aliases         = ["dev.ckrd.io"]
  price_class     = "PriceClass_100"
  comment         = "alto dev. One origin: the us-east-1 indexer ALB."
  http_version    = "http2and3"
  is_ipv6_enabled = true

  origin {
    domain_name = aws_lb.main.dns_name
    origin_id   = "indexer-alb"

    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "https-only"
      origin_ssl_protocols   = ["TLSv1.2"]
      origin_read_timeout    = 60
    }
  }

  default_cache_behavior {
    target_origin_id         = "indexer-alb"
    viewer_protocol_policy   = "redirect-to-https"
    allowed_methods          = ["GET", "HEAD", "OPTIONS"]
    cached_methods           = ["GET", "HEAD"]
    cache_policy_id          = local.caching_optimized
    origin_request_policy_id = local.all_viewer
    compress                 = true
  }

  dynamic "ordered_cache_behavior" {
    for_each = local.api_paths
    content {
      path_pattern             = ordered_cache_behavior.value
      target_origin_id         = "indexer-alb"
      viewer_protocol_policy   = "https-only"
      allowed_methods          = ["DELETE", "GET", "HEAD", "OPTIONS", "PATCH", "POST", "PUT"]
      cached_methods           = ["GET", "HEAD"]
      cache_policy_id          = local.caching_disabled
      origin_request_policy_id = local.all_viewer
      compress                 = true
    }
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    acm_certificate_arn      = aws_acm_certificate.dev.arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }

  tags = { Name = "alto-dev" }
}
