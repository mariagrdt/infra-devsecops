# Providers required by this project: AWS for the infrastructure, TLS for the SSH key, Local for writing files to disk
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.0"
    }
  }
}


provider "aws" {
  region = var.region
}

# Récupère automatiquement la dernière image Ubuntu
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical (Ubuntu)

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }
}

# Crée var.instance_count instances EC2 identiques
resource "aws_instance" "server" {
  count = var.instance_count

  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.server.id]
  key_name               = aws_key_pair.server.key_name

  tags = {
    Name = "${var.project_name}-server-${count.index + 1}"
  }

  # Require a token before answering metadata requests (protects against SSRF)
  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    encrypted = true
  }


}

# Affiche les IP publiques après création
output "public_ips" {
  description = "Public IPs of the servers"
  value       = aws_instance.server[*].public_ip
}

output "ssh_commands" {
  description = "Ready-to-use SSH commands"
  value       = [for ip in aws_instance.server[*].public_ip : "ssh -i ${abspath(path.module)}/${var.project_name}-key.pem ubuntu@${ip}"]
}
