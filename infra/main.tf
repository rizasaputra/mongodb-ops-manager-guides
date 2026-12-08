# Lab VMs for the Ops Manager guides: opsmgr-1 plus three empty MongoDB nodes.
# The VMs are left unconfigured on purpose. The guides cover hostnames, time sync,
# and all software installation.

data "aws_vpc" "lab" {
  filter {
    name   = "tag:Name"
    values = [var.vpc_name]
  }
}

data "aws_subnets" "public" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.lab.id]
  }
  filter {
    name   = "tag:Name"
    values = ["${var.public_subnet_name_prefix}*"]
  }
}

data "aws_subnet" "public" {
  for_each = toset(data.aws_subnets.public.ids)
  id       = each.value
}

# Red Hat's official RHEL images (owner 309956199498). These carry an hourly RHEL license fee.
data "aws_ami" "rhel" {
  most_recent = true
  owners      = ["309956199498"]

  filter {
    name   = "name"
    values = [var.ami_name_filter]
  }
  filter {
    name   = "architecture"
    values = ["x86_64"]
  }
  filter {
    name   = "state"
    values = ["available"]
  }
}

locals {
  # One public subnet per AZ, AZs in sorted order.
  subnet_by_az = { for s in data.aws_subnet.public : s.availability_zone => s.id }
  azs          = sort(keys(local.subnet_by_az))

  hosts = {
    "opsmgr-1" = { type = var.opsmgr_instance_type, disk = var.opsmgr_disk_gb, az = local.azs[0], sg = aws_security_group.opsmgr.id }
    "new-1"    = { type = var.node_instance_type, disk = var.node_disk_gb, az = local.azs[0], sg = aws_security_group.nodes.id }
    "new-2"    = { type = var.node_instance_type, disk = var.node_disk_gb, az = local.azs[1], sg = aws_security_group.nodes.id }
    "new-3"    = { type = var.node_instance_type, disk = var.node_disk_gb, az = local.azs[2], sg = aws_security_group.nodes.id }
  }
}

check "three_azs" {
  assert {
    condition     = length(local.azs) >= 3
    error_message = "Need public subnets in at least three AZs that match public_subnet_name_prefix."
  }
}

# --- Security groups -------------------------------------------------------
# Rules are separate resources, so the two groups can reference each other.

resource "aws_security_group" "opsmgr" {
  name        = "${var.name_prefix}-opsmgr-sg"
  description = "Ops Manager host"
  vpc_id      = data.aws_vpc.lab.id
  tags        = { Name = "${var.name_prefix}-opsmgr-sg" }
}

resource "aws_security_group" "nodes" {
  name        = "${var.name_prefix}-nodes-sg"
  description = "MongoDB nodes"
  vpc_id      = data.aws_vpc.lab.id
  tags        = { Name = "${var.name_prefix}-nodes-sg" }
}

# Ops Manager host
resource "aws_vpc_security_group_ingress_rule" "opsmgr_ssh_admin" {
  security_group_id = aws_security_group.opsmgr.id
  description       = "SSH from admin"
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  cidr_ipv4         = var.admin_cidr
}

resource "aws_vpc_security_group_ingress_rule" "opsmgr_http_admin" {
  security_group_id = aws_security_group.opsmgr.id
  description       = "Ops Manager console (HTTP) from admin"
  ip_protocol       = "tcp"
  from_port         = 8080
  to_port           = 8080
  cidr_ipv4         = var.admin_cidr
}

resource "aws_vpc_security_group_ingress_rule" "opsmgr_https_admin" {
  security_group_id = aws_security_group.opsmgr.id
  description       = "Ops Manager console (HTTPS) from admin"
  ip_protocol       = "tcp"
  from_port         = 8443
  to_port           = 8443
  cidr_ipv4         = var.admin_cidr
}

resource "aws_vpc_security_group_ingress_rule" "opsmgr_http_nodes" {
  security_group_id            = aws_security_group.opsmgr.id
  description                  = "Agents on nodes to Ops Manager (HTTP)"
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
  referenced_security_group_id = aws_security_group.nodes.id
}

resource "aws_vpc_security_group_ingress_rule" "opsmgr_https_nodes" {
  security_group_id            = aws_security_group.opsmgr.id
  description                  = "Agents on nodes to Ops Manager (HTTPS)"
  ip_protocol                  = "tcp"
  from_port                    = 8443
  to_port                      = 8443
  referenced_security_group_id = aws_security_group.nodes.id
}

# MongoDB nodes
resource "aws_vpc_security_group_ingress_rule" "nodes_ssh_admin" {
  security_group_id = aws_security_group.nodes.id
  description       = "SSH from admin"
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  cidr_ipv4         = var.admin_cidr
}

resource "aws_vpc_security_group_ingress_rule" "nodes_mongod_self" {
  security_group_id            = aws_security_group.nodes.id
  description                  = "Replica set members"
  ip_protocol                  = "tcp"
  from_port                    = 27017
  to_port                      = 27017
  referenced_security_group_id = aws_security_group.nodes.id
}

resource "aws_vpc_security_group_ingress_rule" "nodes_mongod_opsmgr" {
  security_group_id            = aws_security_group.nodes.id
  description                  = "Ops Manager to managed mongod"
  ip_protocol                  = "tcp"
  from_port                    = 27017
  to_port                      = 27017
  referenced_security_group_id = aws_security_group.opsmgr.id
}

# Terraform removes the default allow-all egress rule, so add it back.
resource "aws_vpc_security_group_egress_rule" "opsmgr_all" {
  security_group_id = aws_security_group.opsmgr.id
  description       = "All outbound"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_egress_rule" "nodes_all" {
  security_group_id = aws_security_group.nodes.id
  description       = "All outbound"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

# --- Instances -------------------------------------------------------------

resource "aws_instance" "host" {
  for_each = local.hosts

  ami                         = data.aws_ami.rhel.id
  instance_type               = each.value.type
  key_name                    = var.key_name
  subnet_id                   = local.subnet_by_az[each.value.az]
  vpc_security_group_ids      = [each.value.sg]
  associate_public_ip_address = true

  root_block_device {
    volume_size           = each.value.disk
    volume_type           = "gp3"
    delete_on_termination = true
    tags                  = { Name = each.key }
  }

  tags = { Name = each.key }

  lifecycle {
    # A newer RHEL AMI must not replace running lab hosts.
    ignore_changes = [ami]
  }
}
