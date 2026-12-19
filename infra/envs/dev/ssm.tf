resource "aws_ssm_parameter" "validator_config" {
  provider = aws.us_east_1
  for_each = local.validator_ip
  name     = "/alto/dev/validators/${each.key}/config.yaml"
  type     = "SecureString"
  value    = coalesce(lookup(var.validator_configs, each.key, ""), "pending-phase-4")
  lifecycle {
    ignore_changes = [value]
  }
}

resource "aws_ssm_parameter" "indexer_config" {
  provider = aws.us_east_1
  name     = "/alto/dev/indexer/config.yaml"
  type     = "SecureString"
  value    = coalesce(var.indexer_config, "pending-phase-4")
  lifecycle {
    ignore_changes = [value]
  }
}

resource "aws_ssm_parameter" "monitoring_config" {
  provider = aws.us_east_1
  name     = "/alto/dev/monitoring/config.yaml"
  type     = "SecureString"
  value    = coalesce(var.monitoring_config, "pending-phase-4")
  lifecycle {
    ignore_changes = [value]
  }
}

resource "aws_ssm_parameter" "hosts" {
  provider = aws.us_east_1
  name     = "/alto/dev/hosts.yaml"
  type     = "String"
  value    = coalesce(var.hosts_yaml, "pending-phase-4")
  lifecycle {
    ignore_changes = [value]
  }
}
