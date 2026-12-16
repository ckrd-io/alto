resource "aws_security_group_rule" "p2p_us_east_1" {
  provider                 = aws.us_east_1
  for_each                 = toset(local.peer_regions["us-east-1"])
  type                     = "ingress"
  security_group_id        = local.validator_sg["us-east-1"]
  source_security_group_id = local.validator_sg[each.value]
  protocol                 = "tcp"
  from_port                = 4545
  to_port                  = 4545
}

resource "aws_security_group_rule" "p2p_us_east_2" {
  provider                 = aws.us_east_2
  for_each                 = toset(local.peer_regions["us-east-2"])
  type                     = "ingress"
  security_group_id        = local.validator_sg["us-east-2"]
  source_security_group_id = local.validator_sg[each.value]
  protocol                 = "tcp"
  from_port                = 4545
  to_port                  = 4545
}

resource "aws_security_group_rule" "p2p_us_west_1" {
  provider                 = aws.us_west_1
  for_each                 = toset(local.peer_regions["us-west-1"])
  type                     = "ingress"
  security_group_id        = local.validator_sg["us-west-1"]
  source_security_group_id = local.validator_sg[each.value]
  protocol                 = "tcp"
  from_port                = 4545
  to_port                  = 4545
}

resource "aws_security_group_rule" "p2p_us_west_2" {
  provider                 = aws.us_west_2
  for_each                 = toset(local.peer_regions["us-west-2"])
  type                     = "ingress"
  security_group_id        = local.validator_sg["us-west-2"]
  source_security_group_id = local.validator_sg[each.value]
  protocol                 = "tcp"
  from_port                = 4545
  to_port                  = 4545
}

resource "aws_security_group_rule" "p2p_from_indexer_us_east_1" {
  provider                 = aws.us_east_1
  type                     = "ingress"
  security_group_id        = local.validator_sg["us-east-1"]
  source_security_group_id = module.network_us_east_1.indexer_sg_id
  protocol                 = "tcp"
  from_port                = 4545
  to_port                  = 4545
}

resource "aws_security_group_rule" "p2p_from_indexer_us_east_2" {
  provider                 = aws.us_east_2
  type                     = "ingress"
  security_group_id        = local.validator_sg["us-east-2"]
  source_security_group_id = module.network_us_east_1.indexer_sg_id
  protocol                 = "tcp"
  from_port                = 4545
  to_port                  = 4545
}

resource "aws_security_group_rule" "p2p_from_indexer_us_west_1" {
  provider                 = aws.us_west_1
  type                     = "ingress"
  security_group_id        = local.validator_sg["us-west-1"]
  source_security_group_id = module.network_us_east_1.indexer_sg_id
  protocol                 = "tcp"
  from_port                = 4545
  to_port                  = 4545
}

resource "aws_security_group_rule" "p2p_from_indexer_us_west_2" {
  provider                 = aws.us_west_2
  type                     = "ingress"
  security_group_id        = local.validator_sg["us-west-2"]
  source_security_group_id = module.network_us_east_1.indexer_sg_id
  protocol                 = "tcp"
  from_port                = 4545
  to_port                  = 4545
}

resource "aws_security_group_rule" "metrics_us_east_1" {
  provider                 = aws.us_east_1
  for_each                 = toset(["9090", "9100"])
  type                     = "ingress"
  security_group_id        = local.validator_sg["us-east-1"]
  source_security_group_id = module.network_us_east_1.monitoring_sg_id
  protocol                 = "tcp"
  from_port                = each.value
  to_port                  = each.value
}

resource "aws_security_group_rule" "metrics_us_east_2" {
  provider                 = aws.us_east_2
  for_each                 = toset(["9090", "9100"])
  type                     = "ingress"
  security_group_id        = local.validator_sg["us-east-2"]
  source_security_group_id = module.network_us_east_1.monitoring_sg_id
  protocol                 = "tcp"
  from_port                = each.value
  to_port                  = each.value
}

resource "aws_security_group_rule" "metrics_us_west_1" {
  provider                 = aws.us_west_1
  for_each                 = toset(["9090", "9100"])
  type                     = "ingress"
  security_group_id        = local.validator_sg["us-west-1"]
  source_security_group_id = module.network_us_east_1.monitoring_sg_id
  protocol                 = "tcp"
  from_port                = each.value
  to_port                  = each.value
}

resource "aws_security_group_rule" "metrics_us_west_2" {
  provider                 = aws.us_west_2
  for_each                 = toset(["9090", "9100"])
  type                     = "ingress"
  security_group_id        = local.validator_sg["us-west-2"]
  source_security_group_id = module.network_us_east_1.monitoring_sg_id
  protocol                 = "tcp"
  from_port                = each.value
  to_port                  = each.value
}

resource "aws_security_group_rule" "indexer_from_alb" {
  provider                 = aws.us_east_1
  type                     = "ingress"
  security_group_id        = module.network_us_east_1.indexer_sg_id
  source_security_group_id = module.network_us_east_1.alb_sg_id
  protocol                 = "tcp"
  from_port                = 8080
  to_port                  = 8080
}

resource "aws_security_group_rule" "indexer_from_validators" {
  provider                 = aws.us_east_1
  for_each                 = local.validator_sg
  type                     = "ingress"
  security_group_id        = module.network_us_east_1.indexer_sg_id
  source_security_group_id = each.value
  protocol                 = "tcp"
  from_port                = 8080
  to_port                  = 8080
}

resource "aws_security_group_rule" "indexer_metrics" {
  provider                 = aws.us_east_1
  for_each                 = toset(["9090", "9100"])
  type                     = "ingress"
  security_group_id        = module.network_us_east_1.indexer_sg_id
  source_security_group_id = module.network_us_east_1.monitoring_sg_id
  protocol                 = "tcp"
  from_port                = each.value
  to_port                  = each.value
}

resource "aws_security_group_rule" "grafana_from_alb" {
  provider                 = aws.us_east_1
  type                     = "ingress"
  security_group_id        = module.network_us_east_1.monitoring_sg_id
  source_security_group_id = module.network_us_east_1.alb_sg_id
  protocol                 = "tcp"
  from_port                = 3000
  to_port                  = 3000
}

resource "aws_security_group_rule" "monitoring_metrics" {
  provider                 = aws.us_east_1
  for_each                 = toset(["9090", "9100"])
  type                     = "ingress"
  security_group_id        = module.network_us_east_1.monitoring_sg_id
  source_security_group_id = module.network_us_east_1.monitoring_sg_id
  protocol                 = "tcp"
  from_port                = each.value
  to_port                  = each.value
}

resource "aws_security_group_rule" "alb_https" {
  provider          = aws.us_east_1
  type              = "ingress"
  security_group_id = module.network_us_east_1.alb_sg_id
  cidr_blocks       = ["0.0.0.0/0"]
  protocol          = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_security_group_rule" "alb_http" {
  provider          = aws.us_east_1
  type              = "ingress"
  security_group_id = module.network_us_east_1.alb_sg_id
  cidr_blocks       = ["0.0.0.0/0"]
  protocol          = "tcp"
  from_port         = 80
  to_port           = 80
}

