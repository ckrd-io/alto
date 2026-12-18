mock_provider "aws" {
  mock_resource "aws_acm_certificate" {
    defaults = {
      arn = "arn:aws:acm:us-east-1:123456789012:certificate/12345678-1234-1234-1234-123456789012"
    }
  }
}

mock_provider "aws" {
  alias = "us_east_1"

  mock_resource "aws_lb" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:loadbalancer/app/alto-dev/50dc6c495c0c9188"
    }
  }

  mock_resource "aws_lb_target_group" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:targetgroup/alto-dev/6d0ecf831eec9f09"
    }
  }

  mock_resource "aws_lb_listener" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:listener/app/alto-dev/50dc6c495c0c9188/f2f7dc8efc522ab2"
    }
  }
}

mock_provider "aws" {
  alias = "us_east_2"
}

mock_provider "aws" {
  alias = "us_west_1"
}

mock_provider "aws" {
  alias = "us_west_2"
}

variables {
  ami_ids = {
    us-east-1 = "ami-aaaaaaaaaaaaaaaa"
    us-east-2 = "ami-bbbbbbbbbbbbbbbb"
    us-west-1 = "ami-cccccccccccccccc"
    us-west-2 = "ami-dddddddddddddddd"
  }
  route53_zone_id = "Z0123456789ABC"
}

run "four_regions_and_locked_ingress" {
  command = plan

  assert {
    condition     = module.network_us_east_1.cidr == "10.0.0.0/16" && module.network_us_east_2.cidr == "10.1.0.0/16" && module.network_us_west_1.cidr == "10.2.0.0/16" && module.network_us_west_2.cidr == "10.3.0.0/16"
    error_message = "each USA region needs its own /16"
  }

  assert {
    condition     = length(output.peering_ids) == 6
    error_message = "four VPCs need a full peering mesh"
  }

  assert {
    condition     = output.indexer_volume_gib == 30 && aws_ebs_volume.indexer.type == "gp3" && aws_ebs_volume.indexer.encrypted
    error_message = "indexer persistence must be an encrypted 30 GiB gp3 volume"
  }

  assert {
    condition     = aws_ebs_volume.indexer.availability_zone == "us-east-1a"
    error_message = "indexer volume must sit with the us-east-1 indexer"
  }

  assert {
    condition = alltrue([
      for rule in aws_security_group_rule.p2p_us_east_1 :
      rule.from_port == 4545 && !contains(coalesce(rule.cidr_blocks, []), "0.0.0.0/0")
    ])
    error_message = "validator P2P must be 4545 from peer security groups, never the world"
  }

  assert {
    condition = alltrue([
      for rule in aws_security_group_rule.indexer_from_validators :
      rule.from_port == 8080 && !contains(coalesce(rule.cidr_blocks, []), "0.0.0.0/0")
    ])
    error_message = "indexer 8080 must be reachable only from validator security groups"
  }

  assert {
    condition     = contains(aws_security_group_rule.alb_https.cidr_blocks, "0.0.0.0/0") && aws_security_group_rule.alb_https.from_port == 443
    error_message = "the only intended public ingress is ALB 443"
  }

  assert {
    condition     = aws_lb_target_group.indexer.port == 8080 && aws_lb_target_group.indexer.health_check[0].path == "/health"
    error_message = "the ALB must health-check the indexer on /health"
  }

  assert {
    condition = alltrue([
      for path in ["/seed*", "/notarization*", "/finalization*", "/block*", "/consensus/ws", "/health", "/runtime-config.js"] :
      contains([for behavior in aws_cloudfront_distribution.dev.ordered_cache_behavior : behavior.path_pattern], path)
    ])
    error_message = "CloudFront must split the indexer API paths"
  }

  assert {
    condition = alltrue([
      for behavior in aws_cloudfront_distribution.dev.ordered_cache_behavior :
      behavior.cache_policy_id == "4135ea2d-6df8-44a3-9df3-4b5a84be39ad" && behavior.origin_request_policy_id == "216adef6-5c7f-47e4-b989-5492eafa07d3"
    ])
    error_message = "API and websocket behaviors must disable caching and forward viewer headers"
  }

  assert {
    condition     = aws_route53_record.indexer.name == "indexer" && contains(aws_route53_record.indexer.records, "10.0.1.20")
    error_message = "private DNS name indexer must point at the indexer address"
  }

  assert {
    condition     = aws_route53_record.dev.name == "dev.ckrd.io"
    error_message = "dev.ckrd.io must be a public alias"
  }

  assert {
    condition = alltrue([
      for param in aws_ssm_parameter.validator_config : param.type == "SecureString"
    ]) && aws_ssm_parameter.indexer_config.type == "SecureString" && aws_ssm_parameter.monitoring_config.type == "SecureString" && aws_ssm_parameter.monitoring_config.name == "/alto/dev/monitoring/config.yaml"
    error_message = "validator, indexer, and monitoring configs must be SecureString parameters"
  }

  assert {
    condition = alltrue([
      for param in aws_ssm_parameter.validator_config : try(nonsensitive(param.value), param.value) == "pending-phase-4"
    ]) && try(nonsensitive(aws_ssm_parameter.indexer_config.value), aws_ssm_parameter.indexer_config.value) == "pending-phase-4" && try(nonsensitive(aws_ssm_parameter.monitoring_config.value), aws_ssm_parameter.monitoring_config.value) == "pending-phase-4" && try(nonsensitive(aws_ssm_parameter.hosts.value), aws_ssm_parameter.hosts.value) == "pending-phase-4"
    error_message = "SSM parameters stay on the pending-phase-4 placeholder until a seed is supplied"
  }

  assert {
    condition     = output.validator_ami_ids["us-east-1"] == "ami-aaaaaaaaaaaaaaaa" && output.validator_ami_ids["us-east-2"] == "ami-bbbbbbbbbbbbbbbb" && output.validator_ami_ids["us-west-1"] == "ami-cccccccccccccccc" && output.validator_ami_ids["us-west-2"] == "ami-dddddddddddddddd" && output.indexer_ami_id == "ami-aaaaaaaaaaaaaaaa" && output.monitoring_ami_id == "ami-aaaaaaaaaaaaaaaa"
    error_message = "each regional validator uses that region's AMI; indexer and monitoring use the us-east-1 AMI"
  }

  assert {
    condition     = var.instance_type == "t4g.micro"
    error_message = "nodes must be t4g.micro unless the variable is overridden"
  }
}

run "ssm_uses_supplied_value_or_placeholder" {
  command = plan

  variables {
    validator_configs = {
      us-east-1 = "validator-us-east-1-fixture"
    }
    indexer_config    = "indexer-config-fixture"
    monitoring_config = "monitoring-config-fixture"
    hosts_yaml        = "hosts-yaml-fixture"
  }

  assert {
    condition = try(nonsensitive(aws_ssm_parameter.validator_config["us-east-1"].value), aws_ssm_parameter.validator_config["us-east-1"].value) == "validator-us-east-1-fixture" && try(nonsensitive(aws_ssm_parameter.validator_config["us-east-2"].value), aws_ssm_parameter.validator_config["us-east-2"].value) == "pending-phase-4" && try(nonsensitive(aws_ssm_parameter.validator_config["us-west-1"].value), aws_ssm_parameter.validator_config["us-west-1"].value) == "pending-phase-4" && try(nonsensitive(aws_ssm_parameter.validator_config["us-west-2"].value), aws_ssm_parameter.validator_config["us-west-2"].value) == "pending-phase-4" && try(nonsensitive(aws_ssm_parameter.indexer_config.value), aws_ssm_parameter.indexer_config.value) == "indexer-config-fixture" && try(nonsensitive(aws_ssm_parameter.monitoring_config.value), aws_ssm_parameter.monitoring_config.value) == "monitoring-config-fixture" && try(nonsensitive(aws_ssm_parameter.hosts.value), aws_ssm_parameter.hosts.value) == "hosts-yaml-fixture"
    error_message = "a non-empty seed is the initial SSM value, and an empty seed stays pending-phase-4"
  }
}

run "ami_ids_rejects_a_missing_region" {
  command = plan

  variables {
    ami_ids = {
      us-east-1 = "ami-aaaaaaaaaaaaaaaa"
      us-east-2 = "ami-bbbbbbbbbbbbbbbb"
      us-west-1 = "ami-cccccccccccccccc"
    }
  }

  expect_failures = [
    var.ami_ids,
  ]
}
