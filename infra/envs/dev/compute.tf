locals {
  prometheus_yml = templatefile("${path.module}/templates/prometheus.yml.tftpl", {
    validator_ips = values(local.validator_ip)
    indexer_ip    = local.indexer_ip
    monitoring_ip = local.monitoring_ip
  })
}

module "validator_us_east_1" {
  source                 = "../../modules/node"
  providers              = { aws = aws.us_east_1 }
  name                   = "alto-dev-validator-us-east-1"
  ami_id                 = try(var.ami_ids["us-east-1"], "ami-00000000")
  instance_type          = var.instance_type
  subnet_id              = module.network_us_east_1.nodes_subnet_id
  private_ip             = local.validator_ip["us-east-1"]
  vpc_security_group_ids = [module.network_us_east_1.validator_sg_id]
  iam_instance_profile   = aws_iam_instance_profile.node.name
  user_data = templatefile("${path.module}/templates/cloud-config.yaml.tftpl", {
    role         = "validator"
    config_param = "/alto/dev/validators/us-east-1/config.yaml"
    mount        = "0"
    prometheus   = ""
  })
}

module "validator_us_east_2" {
  source                 = "../../modules/node"
  providers              = { aws = aws.us_east_2 }
  name                   = "alto-dev-validator-us-east-2"
  ami_id                 = try(var.ami_ids["us-east-2"], "ami-00000000")
  instance_type          = var.instance_type
  subnet_id              = module.network_us_east_2.nodes_subnet_id
  private_ip             = local.validator_ip["us-east-2"]
  vpc_security_group_ids = [module.network_us_east_2.validator_sg_id]
  iam_instance_profile   = aws_iam_instance_profile.node.name
  user_data = templatefile("${path.module}/templates/cloud-config.yaml.tftpl", {
    role         = "validator"
    config_param = "/alto/dev/validators/us-east-2/config.yaml"
    mount        = "0"
    prometheus   = ""
  })
}

module "validator_us_west_1" {
  source                 = "../../modules/node"
  providers              = { aws = aws.us_west_1 }
  name                   = "alto-dev-validator-us-west-1"
  ami_id                 = try(var.ami_ids["us-west-1"], "ami-00000000")
  instance_type          = var.instance_type
  subnet_id              = module.network_us_west_1.nodes_subnet_id
  private_ip             = local.validator_ip["us-west-1"]
  vpc_security_group_ids = [module.network_us_west_1.validator_sg_id]
  iam_instance_profile   = aws_iam_instance_profile.node.name
  user_data = templatefile("${path.module}/templates/cloud-config.yaml.tftpl", {
    role         = "validator"
    config_param = "/alto/dev/validators/us-west-1/config.yaml"
    mount        = "0"
    prometheus   = ""
  })
}

module "validator_us_west_2" {
  source                 = "../../modules/node"
  providers              = { aws = aws.us_west_2 }
  name                   = "alto-dev-validator-us-west-2"
  ami_id                 = try(var.ami_ids["us-west-2"], "ami-00000000")
  instance_type          = var.instance_type
  subnet_id              = module.network_us_west_2.nodes_subnet_id
  private_ip             = local.validator_ip["us-west-2"]
  vpc_security_group_ids = [module.network_us_west_2.validator_sg_id]
  iam_instance_profile   = aws_iam_instance_profile.node.name
  user_data = templatefile("${path.module}/templates/cloud-config.yaml.tftpl", {
    role         = "validator"
    config_param = "/alto/dev/validators/us-west-2/config.yaml"
    mount        = "0"
    prometheus   = ""
  })
}

module "indexer" {
  source                 = "../../modules/node"
  providers              = { aws = aws.us_east_1 }
  name                   = "alto-dev-indexer"
  ami_id                 = try(var.ami_ids["us-east-1"], "ami-00000000")
  instance_type          = var.instance_type
  subnet_id              = module.network_us_east_1.nodes_subnet_id
  private_ip             = local.indexer_ip
  vpc_security_group_ids = [module.network_us_east_1.indexer_sg_id]
  iam_instance_profile   = aws_iam_instance_profile.node.name
  user_data = templatefile("${path.module}/templates/cloud-config.yaml.tftpl", {
    role         = "indexer"
    config_param = "/alto/dev/indexer/config.yaml"
    mount        = "1"
    prometheus   = ""
  })
}

module "monitoring" {
  source                 = "../../modules/node"
  providers              = { aws = aws.us_east_1 }
  name                   = "alto-dev-monitoring"
  ami_id                 = try(var.ami_ids["us-east-1"], "ami-00000000")
  instance_type          = var.instance_type
  subnet_id              = module.network_us_east_1.nodes_subnet_id
  private_ip             = local.monitoring_ip
  vpc_security_group_ids = [module.network_us_east_1.monitoring_sg_id]
  iam_instance_profile   = aws_iam_instance_profile.node.name
  user_data = templatefile("${path.module}/templates/cloud-config.yaml.tftpl", {
    role         = "monitoring"
    config_param = "/alto/dev/monitoring/config.yaml"
    mount        = "0"
    prometheus   = local.prometheus_yml
  })
}

resource "aws_ebs_volume" "indexer" {
  provider          = aws.us_east_1
  availability_zone = "us-east-1a"
  size              = 30
  type              = "gp3"
  encrypted         = true
  tags              = { Name = "alto-dev-indexer" }
}

resource "aws_volume_attachment" "indexer" {
  provider    = aws.us_east_1
  device_name = "/dev/xvdf"
  volume_id   = aws_ebs_volume.indexer.id
  instance_id = module.indexer.instance_id
}
