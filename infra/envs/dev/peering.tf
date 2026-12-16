module "peer_use1_use2" {
  source = "../../modules/peering"
  providers = {
    aws.requester = aws.us_east_1
    aws.accepter  = aws.us_east_2
  }
  name                     = "alto-dev-use1-use2"
  requester_vpc_id         = module.network_us_east_1.vpc_id
  accepter_vpc_id          = module.network_us_east_2.vpc_id
  requester_cidr           = "10.0.0.0/16"
  accepter_cidr            = "10.1.0.0/16"
  accepter_region          = "us-east-2"
  requester_route_table_id = module.network_us_east_1.route_table_id
  accepter_route_table_id  = module.network_us_east_2.route_table_id
}

module "peer_use1_usw1" {
  source = "../../modules/peering"
  providers = {
    aws.requester = aws.us_east_1
    aws.accepter  = aws.us_west_1
  }
  name                     = "alto-dev-use1-usw1"
  requester_vpc_id         = module.network_us_east_1.vpc_id
  accepter_vpc_id          = module.network_us_west_1.vpc_id
  requester_cidr           = "10.0.0.0/16"
  accepter_cidr            = "10.2.0.0/16"
  accepter_region          = "us-west-1"
  requester_route_table_id = module.network_us_east_1.route_table_id
  accepter_route_table_id  = module.network_us_west_1.route_table_id
}

module "peer_use1_usw2" {
  source = "../../modules/peering"
  providers = {
    aws.requester = aws.us_east_1
    aws.accepter  = aws.us_west_2
  }
  name                     = "alto-dev-use1-usw2"
  requester_vpc_id         = module.network_us_east_1.vpc_id
  accepter_vpc_id          = module.network_us_west_2.vpc_id
  requester_cidr           = "10.0.0.0/16"
  accepter_cidr            = "10.3.0.0/16"
  accepter_region          = "us-west-2"
  requester_route_table_id = module.network_us_east_1.route_table_id
  accepter_route_table_id  = module.network_us_west_2.route_table_id
}

module "peer_use2_usw1" {
  source = "../../modules/peering"
  providers = {
    aws.requester = aws.us_east_2
    aws.accepter  = aws.us_west_1
  }
  name                     = "alto-dev-use2-usw1"
  requester_vpc_id         = module.network_us_east_2.vpc_id
  accepter_vpc_id          = module.network_us_west_1.vpc_id
  requester_cidr           = "10.1.0.0/16"
  accepter_cidr            = "10.2.0.0/16"
  accepter_region          = "us-west-1"
  requester_route_table_id = module.network_us_east_2.route_table_id
  accepter_route_table_id  = module.network_us_west_1.route_table_id
}

module "peer_use2_usw2" {
  source = "../../modules/peering"
  providers = {
    aws.requester = aws.us_east_2
    aws.accepter  = aws.us_west_2
  }
  name                     = "alto-dev-use2-usw2"
  requester_vpc_id         = module.network_us_east_2.vpc_id
  accepter_vpc_id          = module.network_us_west_2.vpc_id
  requester_cidr           = "10.1.0.0/16"
  accepter_cidr            = "10.3.0.0/16"
  accepter_region          = "us-west-2"
  requester_route_table_id = module.network_us_east_2.route_table_id
  accepter_route_table_id  = module.network_us_west_2.route_table_id
}

module "peer_usw1_usw2" {
  source = "../../modules/peering"
  providers = {
    aws.requester = aws.us_west_1
    aws.accepter  = aws.us_west_2
  }
  name                     = "alto-dev-usw1-usw2"
  requester_vpc_id         = module.network_us_west_1.vpc_id
  accepter_vpc_id          = module.network_us_west_2.vpc_id
  requester_cidr           = "10.2.0.0/16"
  accepter_cidr            = "10.3.0.0/16"
  accepter_region          = "us-west-2"
  requester_route_table_id = module.network_us_west_1.route_table_id
  accepter_route_table_id  = module.network_us_west_2.route_table_id
}
