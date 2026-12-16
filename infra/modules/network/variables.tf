variable "name" {
  type = string
}

variable "cidr" {
  type = string
}

variable "az" {
  type = string
}

variable "subnet_cidr" {
  type = string
}

variable "extra_az" {
  type    = string
  default = null
}

variable "extra_subnet_cidr" {
  type    = string
  default = null
}

variable "is_primary" {
  type    = bool
  default = false
}
