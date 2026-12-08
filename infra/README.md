# Lab Infrastructure on AWS (Author Notes)

Terraform for the four empty lab VMs that the guides use: `opsmgr-1`, `new-1`, `new-2`, `new-3`. This is a helper for the author. It is not part of the published guides, which target on-premises VMs.

The VMs are left unconfigured. Hostnames, `/etc/hosts`, time sync, and all software installation follow the guides.

## What it creates

| Resource | Details |
|----------|---------|
| `opsmgr-1` | `m5.xlarge` (4 vCPU, 16 GB), 100 GB gp3, in the first AZ |
| `new-1`, `new-2`, `new-3` | `m5.large` (2 vCPU, 8 GB), 50 GB gp3, one per AZ |
| `<name-prefix>-opsmgr-sg` | Inbound 22, 8080, 8443 from `admin_cidr`. Inbound 8080, 8443 from the nodes SG |
| `<name-prefix>-nodes-sg` | Inbound 22 from `admin_cidr`. Inbound 27017 from itself and from the Ops Manager SG |

- AMI: latest RHEL 10 x86_64 published by Red Hat. It has an hourly RHEL license fee.
- Every host gets a public IP, so it can reach the Internet through the public subnet.
- Every resource gets the tag `project = <project_tag>`.

It uses an existing VPC, existing public subnets (one per AZ, at least three AZs), and an existing key pair. It creates no IAM resources.

## Prerequisites

- Terraform 1.6 or later.
- AWS CLI with a logged-in profile.
- An existing VPC with public subnets in three AZs, and an EC2 key pair, in the target region.

## Create the lab

1. Log in to AWS:

   ```bash
   aws login --profile <aws-cli-profile>
   ```

2. Create your variables file:

   ```bash
   cd infra
   ```

   ```bash
   cp terraform.tfvars.example terraform.tfvars
   ```

   Fill in every value. Get your public IP for `admin_cidr`:

   ```bash
   curl -s https://checkip.amazonaws.com
   ```

3. Initialize and review:

   ```bash
   terraform init
   ```

   ```bash
   terraform plan
   ```

   Expected: `Plan: 16 to add, 0 to change, 0 to destroy.` That is 4 instances, 2 security groups, and 10 security group rules.

4. Create:

   ```bash
   terraform apply
   ```

5. Read the addresses and SSH commands:

   ```bash
   terraform output hosts
   ```

   ```bash
   terraform output ssh_commands
   ```

   Use the private IPs for `/etc/hosts` in the install guide.

## If your public IP changes

Update `admin_cidr` in `terraform.tfvars`, then:

```bash
terraform apply
```

Only the admin rules change. The instances stay.

## Destroy the lab

```bash
terraform destroy
```

This terminates the four instances, deletes their root volumes, and deletes both security groups with their rules. All lab data is lost, including the encryption key files and the lab CA. Copy anything you need off the hosts first.

## Notes

- State is local (`terraform.tfstate`) and git-ignored. Do not delete it while the lab exists, or `destroy` cannot find the resources.
- A newer RHEL AMI does not replace running hosts (`ignore_changes = [ami]`). It applies to the next new lab.
- Cost: four instances plus the RHEL license fee per hour. Destroy the lab when you finish.
