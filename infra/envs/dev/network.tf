module "network_us_east_1" {
  source            = "../../modules/network"
  providers         = { aws = aws.us_east_1 }
  name              = "alto-dev-us-east-1"
  cidr              = "10.0.0.0/16"
  az                = "us-east-1a"
  subnet_cidr       = "10.0.1.0/24"
  extra_az          = "us-east-1b"
  extra_subnet_cidr = "10.0.2.0/24"
  is_primary        = true
}

module "network_us_east_2" {
  source      = "../../modules/network"
  providers   = { aws = aws.us_east_2 }
  name        = "alto-dev-us-east-2"
  cidr        = "10.1.0.0/16"
  az          = "us-east-2a"
  subnet_cidr = "10.1.1.0/24"
}

module "network_us_west_1" {
  source      = "../../modules/network"
  providers   = { aws = aws.us_west_1 }
  name        = "alto-dev-us-west-1"
  cidr        = "10.2.0.0/16"
  az          = "us-west-1a"
  subnet_cidr = "10.2.1.0/24"
}

module "network_us_west_2" {
  source      = "../../modules/network"
  providers   = { aws = aws.us_west_2 }
  name        = "alto-dev-us-west-2"
  cidr        = "10.3.0.0/16"
  az          = "us-west-2a"
  subnet_cidr = "10.3.1.0/24"
}

locals {
  vpc_id = {
    us-east-1 = module.network_us_east_1.vpc_id
    us-east-2 = module.network_us_east_2.vpc_id
    us-west-1 = module.network_us_west_1.vpc_id
    us-west-2 = module.network_us_west_2.vpc_id
  }
  route_table_id = {
    us-east-1 = module.network_us_east_1.route_table_id
    us-east-2 = module.network_us_east_2.route_table_id
    us-west-1 = module.network_us_west_1.route_table_id
    us-west-2 = module.network_us_west_2.route_table_id
  }
  validator_sg = {
    us-east-1 = module.network_us_east_1.validator_sg_id
    us-east-2 = module.network_us_east_2.validator_sg_id
    us-west-1 = module.network_us_west_1.validator_sg_id
    us-west-2 = module.network_us_west_2.validator_sg_id
  }
  cidr = {
    us-east-1 = "10.0.0.0/16"
    us-east-2 = "10.1.0.0/16"
    us-west-1 = "10.2.0.0/16"
    us-west-2 = "10.3.0.0/16"
  }
}
