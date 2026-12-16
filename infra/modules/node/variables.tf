variable "name" {
  type = string
}

variable "ami_id" {
  type = string
}

variable "instance_type" {
  type    = string
  default = "t4g.micro"
}

variable "subnet_id" {
  type = string
}

variable "private_ip" {
  type = string
}

variable "vpc_security_group_ids" {
  type = list(string)
}

variable "iam_instance_profile" {
  type = string
}

variable "user_data" {
  type = string
}

variable "root_volume_size" {
  type    = number
  default = 8
}
