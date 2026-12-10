# WordPress Application Infrastructure (Repository 2)

The application and compute layers of the WordPress deployment: load balancer, EC2 Auto Scaling, RDS database and EFS shared storage. It runs on top of the network, certificate and KMS keys created by [wp-platform-infra](https://github.com/Vilina/wp-platform-infra) (Repository 1) and reads their identifiers from SSM Parameter Store under `/platform/<env>/`.

Each environment (`dev`, `prod`) is a separate deployment of the same code with its own variables and its own state.

## Architecture

![Resources created in each environment](docs/architecture.svg)

Each environment (`dev`, `prod`) gets this layout: wp-platform-infra creates the network, DNS zone, certificate, KMS keys and SSM exports; this repo adds the load balancer, servers, shared files, database, security groups and secrets. `wp-platform-infra/bootstrap` (state bucket, GitHub OIDC roles, server roles) is shared by both environments.

Request path: Route 53 → load balancer (HTTPS) → servers in private subnets → EFS (`wp-content`) and RDS. Servers reach the internet only outbound, through the NAT gateway.

### Roles and access

![Who gets which role and what it can do](docs/access.svg)

CI (continuous integration) signs in to AWS through GitHub OIDC; no AWS keys are stored in GitHub. Plan roles are read-only. The dev apply roles may change only resources tagged `Environment=dev`; prod apply roles are administrators, but run only after approval in the `prod` GitHub environment. The CI roles and the server roles are created in `wp-platform-infra/bootstrap`.

### Running sites

Addresses come from the platform's `domain_name`.

| dev: [dev.vilina.c-loud.am](https://dev.vilina.c-loud.am) | prod: [vilina.c-loud.am](https://vilina.c-loud.am) |
| --- | --- |
| ![dev site](docs/site-dev.png) | ![prod site](docs/site-prod.png) |

Screenshots taken on 2026-12-11.

## Project structure

```text
wp-app/
├── .github/
│   ├── workflows/      # terraform-verify (PRs), terraform-apply (merge to main), terraform-destroy (manual)
│   └── scripts/        # plan-summary.sh: plan → Markdown for the run summary
├── config/
│   ├── dev.backend     # S3 backend settings for dev  (key app/dev/terraform.tfstate)
│   ├── dev.tfvars      # dev variables
│   ├── prod.backend    # S3 backend settings for prod (key app/prod/terraform.tfstate)
│   └── prod.tfvars     # prod variables
├── docs/               # architecture.svg, access.svg (diagrams), site screenshots
├── packer/             # golden AMI with WordPress: wordpress.pkr.hcl + install.sh
├── terraform.tf        # Terraform version, AWS provider, default tags, empty S3 backend
├── variables.tf        # Input variables
├── locals.tf           # Naming prefix, platform SSM path, account lookups
├── platform.tf         # Reads the platform's SSM exports (VPC, subnets, certificate, KMS keys, DNS)
├── security-groups.tf  # ALB and EC2 security groups
├── alb.tf              # Application Load Balancer, HTTPS/HTTP listeners, target group
├── compute.tf          # Golden AMI lookup, launch template, Auto Scaling group, CPU scaling
├── database.tf       # RDS MySQL, parameter group (SSL only), password secret in Secrets Manager
├── efs.tf            # EFS for wp-content: access point (runs as apache), TLS + IAM-only access
├── wordpress.tf      # Salts and first-admin secrets, server role lookup, boot script inputs
├── templates/        # user-data.sh.tftpl: boot script (mount EFS, wp-config.php, first install)
├── dns.tf              # Route 53 alias record for the environment's domain
└── outputs.tf          # Terraform outputs
```

## Remote state

State lives in the bucket created by the platform repo's `bootstrap/`, encrypted with its KMS key. The platform uses `platform/<env>/`; this repo uses `app/<env>/`.

| Environment | Backend file | State key |
| --- | --- | --- |
| dev | `config/dev.backend` | `app/dev/terraform.tfstate` |
| prod | `config/prod.backend` | `app/prod/terraform.tfstate` |

## Configuration

Everything environment-specific is set in files, not in the code. Change the file, then plan and apply.

| Where | What it sets |
| --- | --- |
| `config/<env>.tfvars` | Per-environment values (table below) |
| `config/<env>.backend` | State bucket, state key, region and state KMS key (from bootstrap's outputs) |
| SSM `/platform/<env>/...` | Network, certificate, KMS keys and domain: set in [wp-platform-infra's configuration](https://github.com/Vilina/wp-platform-infra#configuration), read here at plan time |
| `packer/wordpress.pkr.hcl` variables | Golden AMI: `aws_region` (`eu-central-1`), build `instance_type` (`t3.micro`), `wordpress_version` (`7.1.5`) and its `wordpress_sha1` |
| GitHub repository and environment variables | Role ARNs, region and Terraform version for the workflows. See [Deployment lifecycle](#deployment-lifecycle), step 2 |

The site address is not set here: it comes from the platform's `domain_name` (currently `dev.vilina.c-loud.am` and `vilina.c-loud.am`).

Variables in `config/<env>.tfvars` (defined in `variables.tf`):

| Variable | dev | prod | What it sets |
| --- | --- | --- | --- |
| `environment` | `dev` | `prod` | Prefix of every resource name (`dev-wp-alb`) and the `Environment` tag |
| `aws_region` | `eu-central-1` | `eu-central-1` | Region; must match the platform |
| `project_name` | `wp` (default) | `wp` (default) | Second part of resource names; the server role must be `<environment>-<project_name>-ec2` |
| `tags` | `{}` (default) | `{}` (default) | Extra tags on every resource |
| `platform_ssm_prefix` | `/platform` (default) | `/platform` (default) | Where the platform exports are read from |
| `instance_type` | `t3.micro` | `t3.micro` | Server size |
| `asg_min_size` / `asg_max_size` | `1` / `2` | `2` / `6` | Number of servers |
| `asg_cpu_target` | `60` | `60` | Average CPU % the Auto Scaling group keeps |
| `ami_name_pattern` | `wp-golden-*` (default) | `wp-golden-*` (default) | Which golden AMI to use (newest match) |
| `db_instance_class` | `db.t3.micro` | `db.t3.micro` | Database size |
| `db_multi_az` | `false` | `false` | Standby database in a second AZ |
| `db_allocated_storage` | `20` (default) | `20` (default) | Database storage in GiB |
| `db_backup_retention_days` | `1` | `7` | Days of automatic backups |
| `db_skip_final_snapshot` | `true` | `true` | Destroy without a final snapshot |
| `db_password_version` | `1` (default) | `1` (default) | Raise by one to generate a new database password |
| `wp_site_title` | `WordPress on AWS` (default) | same | Site title at install |
| `wp_admin_email` | `null` (default) | `null` (default) | First admin's e-mail; null means `admin@<domain_name>` |
| `wp_secrets_version` | `1` (default) | `1` (default) | Raise by one to generate new salts and admin password |

## Deployment lifecycle

Four layers, deployed in this order. Each later layer reads what the earlier one created.

| Layer | Where | How it's deployed | How often |
| --- | --- | --- | --- |
| 1. Bootstrap | [`wp-platform-infra/bootstrap`](https://github.com/Vilina/wp-platform-infra/tree/main/bootstrap) | **From your laptop** with an admin IAM user (`terraform apply`) | Once, then again only when CI or server roles change |
| 2. Platform | [wp-platform-infra](https://github.com/Vilina/wp-platform-infra) | GitHub Actions | Every merge to `main` |
| 3. Golden AMI | `wp-app/packer/` | **From your laptop** with Packer | When the image changes (OS, PHP, WordPress version) |
| 4. Application | this repo | GitHub Actions | Every merge to `main` |

### First deploy (empty account)

Prerequisite: a Route 53 public hosted zone already exists in the account. Its name is set in `hosted_zone_name` and each environment's site address in `domain_name`, both in wp-platform-infra `config/<env>.tfvars` (currently `vilina.c-loud.am`, with `dev.vilina.c-loud.am` for dev). Terraform only looks the zone up; it never creates or deletes it.

1. **Bootstrap, from the laptop.** It creates the state bucket and its KMS key, the GitHub OIDC provider, the 8 CI roles and the 2 server roles. CI can't create these itself, because the roles are what CI signs in with.
   ```bash
   cd wp-platform-infra/bootstrap && terraform init && terraform apply
   ```
   Its state stays on the laptop (`bootstrap/terraform.tfstate`, git-ignored); keep a copy.
2. **GitHub setup, in both repos** (values from `terraform output` in `bootstrap/`; which repositories may sign in is set in bootstrap's `github_repository` and `additional_repositories`):
   - Environments `dev` and `prod`, each limited to the `main` branch; add yourself as required reviewer on `prod`.
   - Repository variables `AWS_DEV_PLAN_ROLE_ARN`, `AWS_PROD_PLAN_ROLE_ARN`, `AWS_REGION`, `TF_VERSION`.
   - Environment variable `AWS_APPLY_ROLE_ARN` in `dev` and in `prod`.
3. **Platform:** merge to `main` in wp-platform-infra (or run **Terraform Apply**). Dev applies, then prod after your approval. It creates the network, certificate, KMS keys and the SSM exports under `/platform/<env>/`.
4. **Golden AMI, from the laptop**, once the platform exists:
   ```bash
   cd wp-app/packer && packer init . && packer build .
   ```
5. **Application:** merge to `main` in wp-app (or run **Terraform Apply**). Dev applies, then prod after approval. The first server installs WordPress.

### Changing things later

- Infrastructure changes: pull request → **Terraform Verify** (fmt, validate, Trivy, plans) → merge → **Terraform Apply**.
- A change in `bootstrap/` (CI roles, server roles): **apply it from the laptop first**, then merge. The workflows ignore `bootstrap/`.
- New image: build with Packer, then apply wp-app; the Auto Scaling group replaces the servers (instance refresh).

### Destroy and rebuild

- **Destroy:** run **Terraform Destroy** (pick the environment, retype its name) in **wp-app first, then wp-platform-infra**. The platform can't be removed while the application still uses its network and keys.
- Bootstrap and the AMI stay; they cost almost nothing.
- **Rebuild:** run **Terraform Apply** in wp-platform-infra, then in wp-app. No laptop steps needed.
- Deleting bootstrap is the very last step, only when nothing is left: see [`wp-platform-infra/bootstrap`](https://github.com/Vilina/wp-platform-infra/tree/main/bootstrap).

## Running locally

Requires Terraform 1.10+ and AWS credentials for the account. The platform must already be deployed in the environment.

Dev (prod is the same with `prod` in place of `dev`):

```bash
terraform init -reconfigure -backend-config=config/dev.backend
```

```bash
terraform plan -var-file=config/dev.tfvars
```

Always run `init -reconfigure` with the matching backend file when switching environments.
