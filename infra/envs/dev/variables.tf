variable "ami_id" {
  description = "Ubuntu 24.04 ARM64 AMI from packer/alto.pkr.hcl, copied into every region."
  type        = string
}

variable "route53_zone_id" {
  description = "Existing public hosted zone for ckrd.io. This stack does not create the parent zone."
  type        = string
}

variable "instance_type" {
  type    = string
  default = "t4g.micro"
}
