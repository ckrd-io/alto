resource "aws_vpc" "this" {
  cidr_block           = var.cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = var.name }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = var.name }
}

resource "aws_subnet" "nodes" {
  vpc_id                  = aws_vpc.this.id
  cidr_block              = var.subnet_cidr
  availability_zone       = var.az
  map_public_ip_on_launch = true
  tags                    = { Name = "${var.name}-nodes" }
}

resource "aws_subnet" "extra" {
  count                   = var.extra_subnet_cidr == null ? 0 : 1
  vpc_id                  = aws_vpc.this.id
  cidr_block              = var.extra_subnet_cidr
  availability_zone       = var.extra_az
  map_public_ip_on_launch = true
  tags                    = { Name = "${var.name}-alb" }
}

resource "aws_route_table" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = var.name }
}

resource "aws_route" "default" {
  route_table_id         = aws_route_table.this.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

resource "aws_route_table_association" "nodes" {
  subnet_id      = aws_subnet.nodes.id
  route_table_id = aws_route_table.this.id
}

resource "aws_route_table_association" "extra" {
  count          = length(aws_subnet.extra)
  subnet_id      = aws_subnet.extra[0].id
  route_table_id = aws_route_table.this.id
}

resource "aws_vpc_dhcp_options" "this" {
  domain_name         = "alto.internal"
  domain_name_servers = ["AmazonProvidedDNS"]
  tags                = { Name = var.name }
}

resource "aws_vpc_dhcp_options_association" "this" {
  vpc_id          = aws_vpc.this.id
  dhcp_options_id = aws_vpc_dhcp_options.this.id
}

resource "aws_security_group" "validator" {
  name        = "${var.name}-validator"
  description = "P2P from peered validators and the indexer only"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.name}-validator" }
}

resource "aws_security_group" "indexer" {
  count       = var.is_primary ? 1 : 0
  name        = "${var.name}-indexer"
  description = "Indexer 8080 from the ALB and validators only"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.name}-indexer" }
}

resource "aws_security_group" "monitoring" {
  count       = var.is_primary ? 1 : 0
  name        = "${var.name}-monitoring"
  description = "Prometheus and Grafana. No public ingress."
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.name}-monitoring" }
}

resource "aws_security_group" "alb" {
  count       = var.is_primary ? 1 : 0
  name        = "${var.name}-alb"
  description = "Public 443 only, intended for the CloudFront origin prefix list"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.name}-alb" }
}

resource "aws_security_group_rule" "validator_egress" {
  type              = "egress"
  security_group_id = aws_security_group.validator.id
  protocol          = "-1"
  from_port         = 0
  to_port           = 0
  cidr_blocks       = ["0.0.0.0/0"]
}

resource "aws_security_group_rule" "indexer_egress" {
  count             = var.is_primary ? 1 : 0
  type              = "egress"
  security_group_id = aws_security_group.indexer[0].id
  protocol          = "-1"
  from_port         = 0
  to_port           = 0
  cidr_blocks       = ["0.0.0.0/0"]
}

resource "aws_security_group_rule" "monitoring_egress" {
  count             = var.is_primary ? 1 : 0
  type              = "egress"
  security_group_id = aws_security_group.monitoring[0].id
  protocol          = "-1"
  from_port         = 0
  to_port           = 0
  cidr_blocks       = ["0.0.0.0/0"]
}

resource "aws_security_group_rule" "alb_egress" {
  count                    = var.is_primary ? 1 : 0
  type                     = "egress"
  security_group_id        = aws_security_group.alb[0].id
  protocol                 = "tcp"
  from_port                = 8080
  to_port                  = 8080
  source_security_group_id = aws_security_group.indexer[0].id
}

resource "aws_security_group_rule" "alb_grafana_egress" {
  count                    = var.is_primary ? 1 : 0
  type                     = "egress"
  security_group_id        = aws_security_group.alb[0].id
  protocol                 = "tcp"
  from_port                = 3000
  to_port                  = 3000
  source_security_group_id = aws_security_group.monitoring[0].id
}
