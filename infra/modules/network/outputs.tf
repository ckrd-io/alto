output "vpc_id" {
  value = aws_vpc.this.id
}

output "cidr" {
  value = var.cidr
}

output "route_table_id" {
  value = aws_route_table.this.id
}

output "nodes_subnet_id" {
  value = aws_subnet.nodes.id
}

output "alb_subnet_ids" {
  value = concat([aws_subnet.nodes.id], aws_subnet.extra[*].id)
}

output "validator_sg_id" {
  value = aws_security_group.validator.id
}

output "indexer_sg_id" {
  value = try(aws_security_group.indexer[0].id, null)
}

output "monitoring_sg_id" {
  value = try(aws_security_group.monitoring[0].id, null)
}

output "alb_sg_id" {
  value = try(aws_security_group.alb[0].id, null)
}
