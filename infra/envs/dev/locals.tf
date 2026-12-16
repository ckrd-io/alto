locals {
  caching_disabled  = "4135ea2d-6df8-44a3-9df3-4b5a84be39ad"
  caching_optimized = "658327ea-f89d-4fab-a63d-7e88639e58f6"
  all_viewer        = "216adef6-5c7f-47e4-b989-5492eafa07d3"

  api_paths = [
    "/seed*",
    "/notarization*",
    "/finalization*",
    "/block*",
    "/consensus/ws",
    "/health",
    "/runtime-config.js",
  ]

  alb_paths = {
    "/seed*"             = 10
    "/notarization*"     = 11
    "/finalization*"     = 12
    "/block*"            = 13
    "/consensus/*"       = 14
    "/health"            = 15
    "/runtime-config.js" = 16
  }

  validator_ip = {
    us-east-1 = "10.0.1.10"
    us-east-2 = "10.1.1.10"
    us-west-1 = "10.2.1.10"
    us-west-2 = "10.3.1.10"
  }
  indexer_ip    = "10.0.1.20"
  monitoring_ip = "10.0.1.30"

  peer_regions = {
    us-east-1 = ["us-east-2", "us-west-1", "us-west-2"]
    us-east-2 = ["us-east-1", "us-west-1", "us-west-2"]
    us-west-1 = ["us-east-1", "us-east-2", "us-west-2"]
    us-west-2 = ["us-east-1", "us-east-2", "us-west-1"]
  }
}
