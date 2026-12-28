# infra-devsecops

Small project to practice DevSecOps on AWS. Terraform creates the network and the server, Ansible configures the server, and Docker Compose runs Nginx (HTTPS), Prometheus and Grafana.

## Layout

```
terraform/   network, server, SSH key
ansible/     server configuration and deployment
docker/      containers: nginx (own image), prometheus, grafana, node-exporter, blackbox-exporter
```

| File | What it does |
|---|---|
| `terraform/vpc.tf` | VPC `10.0.0.0/16`, public subnet `10.0.1.0/24`, internet gateway, route table |
| `terraform/security_group.tf` | SSH only from my IP, HTTP and HTTPS from anywhere |
| `terraform/ssh_key.tf` | Generates an RSA key, uploads the public part to AWS, saves the private part as `devsecops-key.pem` |
| `terraform/main.tf` | The EC2 instances (Ubuntu 22.04, t3.micro; how many is set by `instance_count`, default 1), and the `public_ips` and `ssh_commands` outputs |
| `terraform/ansible_inventory.tf` | Writes `ansible/inventory.ini` after each apply: one line per instance IP in `[web]`, shared SSH settings in `[web:vars]` |
| `terraform/variables.tf` | `region`, `instance_type`, `project_name`, `my_ip`, `instance_count` (1 to 5) |
| `ansible/ansible.cfg` | Default inventory (`inventory.ini`) and roles path |
| `ansible/playbook.yml` | Waits until each server answers over SSH, then applies the roles in order |
| `ansible/roles/common` | `deploy` user (bash shell, same SSH key as `ubuntu`), apt cache |
| `ansible/roles/docker` | Docker and Docker Compose, `deploy` added to the `docker` group |
| `ansible/roles/firewall` | UFW: allows SSH, HTTP and HTTPS, then enables the firewall |
| `ansible/roles/tls` | Self-signed certificate, generated only once |
| `ansible/roles/monitoring` | Copies the Prometheus, Blackbox and Grafana configuration; handlers restart a service only when its file changed |
| `ansible/roles/app` | Copies the Compose file, Nginx config and `.env`, then runs `docker compose up -d --build` |
| `ansible/group_vars/all.yml` | Variables shared by every role: `deploy_user`, `deploy_home`, `docker_src_dir`, `compose_file` |
| `ansible/inventory.ini.example` | Inventory template, for running Ansible without Terraform |
| `docker/docker-compose.yml` | Service definitions and volume mounts |
| `docker/nginx/Dockerfile` | Own Nginx image: official image, unused modules removed, latest Alpine patches (`apk upgrade --ignore nginx`) |
| `docker/nginx.conf` | Redirects port 80 to 443, serves HTTPS, proxies `/grafana/` to Grafana |
| `docker/prometheus.yml` | Scrape configuration, every 15 seconds: node-exporter metrics, and the external probe of the VPS through blackbox-exporter |
| `docker/blackbox.yml` | Blackbox test `tls_connect`: opens a TLS handshake on the target |
| `docker/blackbox-targets-example.yml` | Example list of probed domains. The real list (`blackbox-targets.yml`) is not committed |
| `docker/grafana/provisioning/datasources/prometheus.yml` | Grafana datasource as code: Prometheus, with a fixed uid |
| `docker/grafana/provisioning/dashboards/dashboards.yml` | Tells Grafana to load every dashboard JSON from the `json/` folder at startup |
| `docker/grafana/provisioning/dashboards/json/vps-external-probe.json` | Dashboard: VPS status (up/down) and TLS certificate days left |

Local files that are not committed: `terraform/terraform.tfvars` (holds `my_ip`), `docker/.env` (holds the Grafana admin password), `docker/blackbox-targets.yml` (holds the private domains to probe), `ansible/inventory.ini`, and the generated `.pem` and state files.

## Usage

Requirements: Terraform, Ansible, the AWS CLI configured with an IAM user, and an SSH client.

1. Provision the infrastructure:
   ```bash
   cd terraform
   cp terraform.tfvars.example terraform.tfvars   # set my_ip to your public IP with /32
   terraform init
   terraform apply
   ```
   To launch several servers, add `instance_count = 2` (up to 5) to `terraform.tfvars`. At the end, Terraform prints `public_ips` and `ssh_commands`.

2. Configure the servers and start the containers. Terraform has already written the inventory, and `ansible.cfg` points to it:
   ```bash
   cd ../ansible
   ansible-playbook playbook.yml
   ```
   It can run right after `apply`: the playbook waits up to 5 minutes for SSH to answer while the servers boot.

3. Check the result:
   - `https://<public_ip>/` shows the Nginx default page. The browser warns about the self-signed certificate.
   - `https://<public_ip>/grafana/` opens Grafana. Log in as `admin` with the password from `docker/.env`.
   - Prometheus is not public. To open it, run `ssh -N -i terraform/devsecops-key.pem -L 9090:localhost:9090 ubuntu@<public_ip>` and browse to `http://localhost:9090`.
   - To look at the deployed files and containers, log in as `deploy`: `ssh -i terraform/devsecops-key.pem deploy@<public_ip>`, then `docker compose ps`. Use `ubuntu` for administration: `deploy` has no password, so `sudo` does not work there.

4. Destroy when you are done, to stay within the Free Tier:
   ```bash
   cd terraform
   terraform destroy
   ```
   The next `apply` creates a new IP. The inventory is regenerated automatically.

## Design choices

- **Two firewalls.** The security group filters traffic before it reaches the machine. UFW filters it again on the machine. If one is misconfigured, the other still applies.
- **Key-based SSH only.** No password login. The private key is stored with `0400` permissions and never committed.
- **Monitoring is not public.** Prometheus listens on `127.0.0.1` only. Grafana is reached through Nginx, with its own login.
- **Self-signed certificate.** Let's Encrypt does not issue certificates for a bare IP address. With a domain name and a fixed IP, I would switch to Let's Encrypt.
- **No WAF.** AWS WAF attaches to a load balancer, CloudFront or API Gateway, not to a single EC2 instance, and it is not free. Brute force on SSH is limited by the source IP restriction. Nginx rate limiting and fail2ban are the next things I would add.
- **External probe of my production VPS.** Blackbox-exporter, driven by Prometheus, opens a TLS handshake on my VPS every 15 seconds: it checks the service answers as a user would see it, and reports the certificate expiry date. node-exporter tells me if the machine is healthy; the probe tells me if the service works from outside.
- **Monitoring as code.** The Grafana datasource and dashboards are provisioned from files in this repository. After `terraform destroy` and a new `apply`, they come back without any manual step. Only the metrics history is lost, which is an accepted trade-off for a disposable lab (a persistent EBS volume would keep it, at a cost).
- **Ansible roles.** Each step of the configuration (user, Docker, firewall, certificate, monitoring, application) is its own role, with shared variables in `group_vars`. A role can be read, changed or reused on its own.
- **Several servers with one variable.** `instance_count` creates identical servers; the inventory lists them all in one group, so the same playbook configures every one of them. Each server runs its own full stack: there is no load balancer and no shared monitoring yet.
- **Restart only what changed.** Ansible handlers restart Prometheus, blackbox-exporter or Grafana only when their configuration file actually changed.
- **What the probe covers.** A successful TLS handshake proves that DNS, the VPS, port 443, the Nginx SNI routing and the certificate are fine. It does not prove that the services behind Nginx work end to end.

### Image scanning

Docker images are pinned to explicit versions and scanned with Trivy in CI.
The pipeline fails on HIGH and CRITICAL vulnerabilities that have a fix.
When a fix exists upstream but is not yet in the official image, a temporary
exception with an expiry date is added to `.trivyignore`, with the reason written next to it.

- **Known limits.** The Terraform state contains the private key in clear text, so a remote encrypted backend would be needed for anything beyond this lab. The `deploy` user is in the `docker` group, which gives root-equivalent rights; this is a trade-off I accepted here.

## Roadmap

- [x] Step 1: first EC2 instance with Terraform
- [x] Step 1b: VPC, security group, SSH key, verified over SSH
- [x] Step 2: Ansible configuration, Docker, UFW, HTTPS with HTTP redirect
- [x] Step 3: Prometheus, Grafana and node-exporter deployed behind Nginx
- [x] Step 4: CI/CD with GitHub Actions, Trivy scan, own Nginx image built and scanned in CI
- [x] Step 4b: external probe of my production VPS (blackbox-exporter), Grafana dashboard provisioned as code
- [x] Step 4c: playbook split into Ansible roles, several servers with `instance_count`
- [ ] Step 5: simulated incident and post-mortem
- [ ] Step 6: architecture diagram and final write-up
- [ ] Step 7: leak prevention
  - [ ] Keep private domains in a local file outside any repository (`~/.config/git/private-patterns`)
  - [ ] Global git pre-commit hook that blocks any commit adding one of these domains
  - [ ] Test: a commit containing a private domain must be refused
- [ ] Step 8: export the Grafana dashboard automatically
  - [ ] Python script that fetches the dashboard from the Grafana API and replaces the JSON file in the repository
  - [ ] Remove the database `id` so the file stays identical from one lab to the next
  - [ ] Refuse to export if a private domain appears in the file
  - [ ] Later: use a Grafana service account token instead of the admin password
- [ ] Step 9: alerting with Alertmanager
  - [ ] Alert when the VPS does not answer (`probe_success == 0` for more than 2 minutes)
  - [ ] Alert when the TLS certificate expires in less than 14 days (renewal by certbot failed)
  - [ ] Send the alerts to a channel I actually read (Discord or e-mail)
  - [ ] Test both alerts on purpose: a wrong port for the first one, a low threshold for the second one
