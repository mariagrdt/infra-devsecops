# Ansible inventory generated from the servers' public IPs
resource "local_file" "ansible_inventory" {
  filename        = "${path.module}/../ansible/inventory.ini"
  file_permission = "0644"
  content         = <<-EOT
    [web]
    %{for ip in aws_instance.server[*].public_ip~}
    ${ip}
    %{endfor~}

    [web:vars]
    ansible_user=ubuntu
    ansible_ssh_private_key_file=${abspath(path.module)}/${var.project_name}-key.pem
    ansible_ssh_common_args='-o StrictHostKeyChecking=accept-new'
  EOT
}
