packer {
  required_version = ">= 1.11.0"
  required_plugins {
    amazon = {
      version = "~> 1.3"
      source  = "github.com/hashicorp/amazon"
    }
  }
}

variable "region" {
  type    = string
  default = "us-east-1"
}

variable "instance_type" {
  type    = string
  default = "t4g.micro"
}

variable "indexer_binary" {
  type    = string
  default = "../target/aarch64-unknown-linux-gnu/release/indexer"
}

variable "validator_binary" {
  type    = string
  default = "../target/aarch64-unknown-linux-gnu/release/validator"
}

variable "dashboard" {
  type    = string
  default = "../deploy/dashboard.json"
}

source "amazon-ebs" "node" {
  ami_name        = "alto-dev-node-{{timestamp}}"
  instance_type   = var.instance_type
  region          = var.region
  ami_regions     = ["us-east-1", "us-east-2", "us-west-1", "us-west-2"]
  ssh_username    = "ubuntu"
  ami_description = "Alto devnet node. Graviton 2 binaries, swap, indexer mount, Prometheus, Grafana. Role is selected by user data."

  source_ami_filter {
    filters = {
      name                = "ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-arm64-server-*"
      root-device-type    = "ebs"
      virtualization-type = "hvm"
    }
    owners      = ["099720109477"]
    most_recent = true
  }

  tags = {
    Name = "alto-dev-node"
    role = "alto-node"
  }
}

build {
  sources = ["source.amazon-ebs.node"]

  provisioner "shell" {
    inline = [
      "sudo apt-get update",
      "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y awscli prometheus prometheus-node-exporter grafana",
    ]
  }

  provisioner "file" {
    source      = var.indexer_binary
    destination = "/tmp/indexer"
  }

  provisioner "file" {
    source      = var.validator_binary
    destination = "/tmp/validator"
  }

  provisioner "file" {
    source      = var.dashboard
    destination = "/tmp/alto-dashboard.json"
  }

  provisioner "file" {
    source      = "files/alto-swap.sh"
    destination = "/tmp/alto-swap.sh"
  }

  provisioner "file" {
    source      = "files/alto-mount.sh"
    destination = "/tmp/alto-mount.sh"
  }

  provisioner "file" {
    source      = "files/alto-config.sh"
    destination = "/tmp/alto-config.sh"
  }

  provisioner "file" {
    source      = "files/alto-boot.sh"
    destination = "/tmp/alto-boot.sh"
  }

  provisioner "file" {
    source      = "files/alto-swap.service"
    destination = "/tmp/alto-swap.service"
  }

  provisioner "file" {
    source      = "files/alto-mount.service"
    destination = "/tmp/alto-mount.service"
  }

  provisioner "file" {
    source      = "files/alto-config.service"
    destination = "/tmp/alto-config.service"
  }

  provisioner "file" {
    source      = "files/alto-validator.service"
    destination = "/tmp/alto-validator.service"
  }

  provisioner "file" {
    source      = "files/alto-indexer.service"
    destination = "/tmp/alto-indexer.service"
  }

  provisioner "file" {
    source      = "files/grafana-datasource.yml"
    destination = "/tmp/grafana-datasource.yml"
  }

  provisioner "file" {
    source      = "files/grafana-dashboard.yml"
    destination = "/tmp/grafana-dashboard.yml"
  }

  provisioner "shell" {
    inline = [
      "sudo install -m 0755 /tmp/indexer /tmp/validator /usr/local/bin/",
      "sudo install -m 0755 /tmp/alto-swap.sh /usr/local/sbin/alto-swap",
      "sudo install -m 0755 /tmp/alto-mount.sh /usr/local/sbin/alto-mount",
      "sudo install -m 0755 /tmp/alto-config.sh /usr/local/sbin/alto-config",
      "sudo install -m 0755 /tmp/alto-boot.sh /usr/local/sbin/alto-boot",
      "sudo install -m 0644 /tmp/alto-swap.service /tmp/alto-mount.service /tmp/alto-config.service /tmp/alto-validator.service /tmp/alto-indexer.service /etc/systemd/system/",
      "sudo mkdir -p /etc/grafana/provisioning/datasources /etc/grafana/provisioning/dashboards /var/lib/grafana/dashboards",
      "sudo install -m 0644 /tmp/grafana-datasource.yml /etc/grafana/provisioning/datasources/prometheus.yml",
      "sudo install -m 0644 /tmp/grafana-dashboard.yml /etc/grafana/provisioning/dashboards/alto.yml",
      "sudo install -m 0644 /tmp/alto-dashboard.json /var/lib/grafana/dashboards/alto.json",
      "sudo systemctl daemon-reload",
    ]
  }
}
