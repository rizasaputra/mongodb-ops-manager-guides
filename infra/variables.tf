variable "region" {
  description = "AWS region for the lab."
  type        = string
}

variable "aws_profile" {
  description = "AWS CLI profile to use. Set to null to use the default credential chain."
  type        = string
  default     = null
}

variable "project_tag" {
  description = "Value of the `project` tag applied to every resource."
  type        = string
}

variable "name_prefix" {
  description = "Prefix for security group names."
  type        = string
}

variable "vpc_name" {
  description = "Name tag of the existing VPC."
  type        = string
}

variable "public_subnet_name_prefix" {
  description = "Name tag prefix of the existing public subnets. One subnet per AZ, at least three AZs."
  type        = string
}

variable "key_name" {
  description = "Name of an existing EC2 key pair in the region."
  type        = string
}

variable "admin_cidr" {
  description = "CIDR allowed to reach SSH and the Ops Manager console, for example \"203.0.113.10/32\"."
  type        = string
}

variable "opsmgr_instance_type" {
  description = "Instance type for opsmgr-1. The guides need 4 vCPU and 16 GB RAM."
  type        = string
  default     = "m5.xlarge"
}

variable "node_instance_type" {
  description = "Instance type for new-1, new-2, new-3. The guides need 2 vCPU and 8 GB RAM."
  type        = string
  default     = "m5.large"
}

variable "opsmgr_disk_gb" {
  description = "Root volume size for opsmgr-1, in GB."
  type        = number
  default     = 100
}

variable "node_disk_gb" {
  description = "Root volume size for each MongoDB node, in GB."
  type        = number
  default     = 50
}

variable "ami_name_filter" {
  description = "Name filter for the RHEL AMI published by Red Hat."
  type        = string
  default     = "RHEL-10*_HVM-*-x86_64-*-Hourly2-GP3"
}
