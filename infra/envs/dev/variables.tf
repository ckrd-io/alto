variable "ami_ids" {
  description = "Ubuntu 24.04 ARM64 AMI from packer/alto.pkr.hcl in each region."
  type        = map(string)

  validation {
    condition     = length(setsubtract(["us-east-1", "us-east-2", "us-west-1", "us-west-2"], keys(var.ami_ids))) == 0 && alltrue([for id in values(var.ami_ids) : can(regex("^ami-[0-9a-f]+$", id))])
    error_message = "ami_ids must include us-east-1, us-east-2, us-west-1, and us-west-2, and every value must match ^ami-[0-9a-f]+$."
  }
}

variable "route53_zone_id" {
  description = "Existing public hosted zone for ckrd.io. This stack does not create the parent zone."
  type        = string
}

variable "instance_type" {
  type    = string
  default = "t4g.micro"
}

variable "validator_configs" {
  description = "Optional initial validator config.yaml contents keyed by region. Empty means pending-phase-4."
  type        = map(string)
  default     = {}
  sensitive   = true
}

variable "indexer_config" {
  description = "Optional initial indexer config.yaml. Empty means pending-phase-4."
  type        = string
  default     = ""
  sensitive   = true
}

variable "monitoring_config" {
  description = "Optional initial monitoring config.yaml. Empty means pending-phase-4."
  type        = string
  default     = ""
  sensitive   = true
}

variable "hosts_yaml" {
  description = "Optional initial hosts.yaml. Empty means pending-phase-4."
  type        = string
  default     = ""
  sensitive   = true
}
