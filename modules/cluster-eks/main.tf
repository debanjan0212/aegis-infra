# A Kubernetes cluster on AWS (EKS), with its own network.
# Nodes sit in private subnets and reach the internet through a NAT gateway.
# Credentials come from the usual AWS environment variables or profile.

terraform {
  required_version = ">= 1.11"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.74.0"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = var.tags
  }
}

variable "name" {
  description = "Cluster name. The network and the IAM roles are named after it."
  type        = string
}

variable "region" {
  description = "AWS region, for example ap-south-1."
  type        = string
}

variable "api_allowed_cidrs" {
  description = "IP ranges allowed to reach the Kubernetes API, for example [\"203.0.113.4/32\"]."
  type        = list(string)

  validation {
    condition     = length(var.api_allowed_cidrs) > 0 && !contains(var.api_allowed_cidrs, "0.0.0.0/0")
    error_message = "List the IP ranges that may reach the Kubernetes API. 0.0.0.0/0 opens it to the whole internet and is refused."
  }
}

variable "kubernetes_version" {
  description = "Kubernetes version. Leave empty for the EKS default."
  type        = string
  default     = null
}

variable "vpc_cidr" {
  description = "Address range of the network."
  type        = string
  default     = "10.30.0.0/16"
}

variable "node_instance_type" {
  description = "Instance type of the nodes."
  type        = string
  default     = "t3.large"
}

variable "node_min" {
  description = "Fewest nodes in the group. Also the number it starts with."
  type        = number
  default     = 2
}

variable "node_max" {
  description = "Most nodes in the group. Nothing adds nodes until an autoscaler is installed in the cluster."
  type        = number
  default     = 4
}

variable "tags" {
  description = "Tags for every resource."
  type        = map(string)
  default     = {}
}

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  zones = slice(data.aws_availability_zones.available.names, 0, 2)
}

# --- Network: two public and two private subnets across two zones ---

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  tags                 = { Name = var.name }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = var.name }
}

# Public subnets hold the NAT gateway and internet-facing load balancers. Nothing in them gets a public IP by default.
resource "aws_subnet" "public" {
  count = 2

  vpc_id                  = aws_vpc.this.id
  availability_zone       = local.zones[count.index]
  cidr_block              = cidrsubnet(var.vpc_cidr, 4, count.index)
  map_public_ip_on_launch = false
  tags                    = { Name = "${var.name}-public-${count.index}", "kubernetes.io/role/elb" = "1" }
}

resource "aws_subnet" "private" {
  count = 2

  vpc_id            = aws_vpc.this.id
  availability_zone = local.zones[count.index]
  cidr_block        = cidrsubnet(var.vpc_cidr, 4, count.index + 8)
  tags              = { Name = "${var.name}-private-${count.index}", "kubernetes.io/role/internal-elb" = "1" }
}

resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = var.name }
}

# shortcut: one NAT gateway serves both zones to keep the bill down. If its zone goes down,
# nodes in the other zone lose outbound internet. Add one per zone before production.
resource "aws_nat_gateway" "this" {
  depends_on = [aws_internet_gateway.this]

  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public[0].id
  tags          = { Name = var.name }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-public" }

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-private" }

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.this.id
  }
}

resource "aws_route_table_association" "public" {
  count = 2

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "private" {
  count = 2

  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}

# --- Roles: one for the control plane, one for the nodes ---

resource "aws_iam_role" "cluster" {
  name = "${var.name}-cluster"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = ["sts:AssumeRole", "sts:TagSession"]
      Principal = { Service = "eks.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "cluster" {
  role       = aws_iam_role.cluster.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}

resource "aws_iam_role" "nodes" {
  name = "${var.name}-nodes"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "nodes" {
  for_each = toset(["AmazonEKSWorkerNodePolicy", "AmazonEKS_CNI_Policy", "AmazonEC2ContainerRegistryPullOnly"])

  role       = aws_iam_role.nodes.name
  policy_arn = "arn:aws:iam::aws:policy/${each.key}"
}

# --- Cluster ---

# Kubernetes Secrets are encrypted with this key before they are stored.
resource "aws_kms_key" "secrets" {
  description             = "Encrypts Kubernetes Secrets of the ${var.name} cluster"
  enable_key_rotation     = true
  deletion_window_in_days = 7
}

resource "aws_eks_cluster" "this" {
  depends_on = [aws_iam_role_policy_attachment.cluster]

  name                      = var.name
  role_arn                  = aws_iam_role.cluster.arn
  version                   = var.kubernetes_version
  enabled_cluster_log_types = ["api", "audit", "authenticator", "controllerManager", "scheduler"]

  # Access is granted through the EKS API only. Whoever creates the cluster starts as its admin,
  # so the platform step can install Argo CD.
  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = true
  }

  # The API has a public address, but only the listed IP ranges can reach it, and the variable above
  # refuses 0.0.0.0/0. Trivy flags any public address at all, so that one check is switched off here.
  # To go fully private, set endpoint_public_access to false and reach the cluster over a VPN or a bastion.
  #trivy:ignore:AWS-0040
  vpc_config {
    subnet_ids              = aws_subnet.private[*].id
    endpoint_private_access = true
    endpoint_public_access  = true
    public_access_cidrs     = var.api_allowed_cidrs
  }

  encryption_config {
    resources = ["secrets"]

    provider {
      key_arn = aws_kms_key.secrets.arn
    }
  }
}

resource "aws_eks_node_group" "main" {
  depends_on = [aws_iam_role_policy_attachment.nodes]

  cluster_name    = aws_eks_cluster.this.name
  node_group_name = "main"
  node_role_arn   = aws_iam_role.nodes.arn
  subnet_ids      = aws_subnet.private[*].id
  instance_types  = [var.node_instance_type]

  scaling_config {
    desired_size = var.node_min
    min_size     = var.node_min
    max_size     = var.node_max
  }

  update_config {
    max_unavailable = 1
  }

  lifecycle {
    ignore_changes = [scaling_config[0].desired_size] # an autoscaler owns this once one is installed
  }
}

# The contract every cluster module keeps: a name and a kubeconfig.
output "name" {
  description = "Cluster name. Part of the contract every cluster module keeps."
  value       = aws_eks_cluster.this.name
}

output "kubeconfig" {
  description = "Kubeconfig for the cluster. Part of the contract every cluster module keeps."
  sensitive   = true
  depends_on  = [aws_eks_node_group.main]

  value = yamlencode({
    apiVersion      = "v1"
    kind            = "Config"
    current-context = var.name
    clusters = [{
      name = var.name
      cluster = {
        server                     = aws_eks_cluster.this.endpoint
        certificate-authority-data = aws_eks_cluster.this.certificate_authority[0].data
      }
    }]
    contexts = [{ name = var.name, context = { cluster = var.name, user = var.name } }]
    users = [{
      name = var.name
      user = {
        exec = {
          apiVersion      = "client.authentication.k8s.io/v1beta1"
          command         = "aws"
          interactiveMode = "Never"
          args            = ["eks", "get-token", "--cluster-name", var.name, "--region", var.region, "--output", "json"]
        }
      }
    }]
  })
}

output "oidc_issuer_url" {
  description = "Address that issues the cluster's identity tokens. Needed when pods get cloud identities."
  value       = aws_eks_cluster.this.identity[0].oidc[0].issuer
}
