variable "region" {
  description = "AWS region where ressources will be created"
  type        = string
  default     = "eu-west-3"
}

variable "instance_type" {
  description = "EC2 instance type to launch"
  type        = string
  default     = "t3.micro"
}

variable "project_name" {
  description = "Name used to prefix and tag all resources"
  type        = string
  default     = "devsecops"
}

variable "my_ip" {
  description = "Operator's public IP (CIDR format) allowed to SSH into the instance"
  type        = string
}

variable "instance_count" {
  description = "Number of EC2 instances to launch (all configured by Ansible)"
  type        = number
  default     = 1

  validation {
    condition     = var.instance_count >= 1 && var.instance_count <= 3
    error_message = "instance_count must be between 1 and 5."
  }
}
