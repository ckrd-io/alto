variable "region" {
  type    = string
  default = "us-east-1"
}

variable "state_bucket" {
  type    = string
  default = "ckrd-alto-tfstate"
}

variable "lock_table" {
  type    = string
  default = "ckrd-alto-tflock"
}

variable "github_repo" {
  description = "GitHub OIDC subject. The repo moved to lowercase ckrd-io/alto."
  type        = string
  default     = "repo:ckrd-io/alto:ref:refs/heads/dev"
}
