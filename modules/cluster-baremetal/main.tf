# A Kubernetes cluster on your own machines, with Talos Linux.
# Talos has no SSH and no shell. Each machine is configured over an API, which is why
# OpenTofu can drive it. Boot every machine from the Talos image first (see docs/targets.md).

terraform {
  required_version = ">= 1.11"
  required_providers {
    talos = {
      source  = "siderolabs/talos"
      version = "0.12.0"
    }
  }
}

variable "name" {
  description = "Cluster name."
  type        = string
}

variable "endpoint" {
  description = "Address of the Kubernetes API, for example https://10.0.0.10:6443. Use a shared IP or a load balancer in front of the control plane machines."
  type        = string
}

variable "controlplane_ips" {
  description = "IP addresses of the control plane machines. Use 1 for a lab, 3 for anything that must stay up."
  type        = list(string)

  validation {
    condition     = length(var.controlplane_ips) % 2 == 1
    error_message = "Use an odd number of control plane machines (1, 3 or 5). An even number cannot keep a majority when one fails."
  }
}

variable "worker_ips" {
  description = "IP addresses of the worker machines."
  type        = list(string)
  default     = []
}

variable "install_disk" {
  description = "Disk on each machine that Talos installs itself to."
  type        = string
  default     = "/dev/sda"
}

variable "talos_version" {
  description = "Talos version the machine configuration is written for."
  type        = string
  default     = "v1.14.7"
}

locals {
  install_patch = yamlencode({ machine = { install = { disk = var.install_disk } } })
}

# The cluster's certificates and keys. They live only in the state, which is encrypted.
resource "talos_machine_secrets" "this" {
  talos_version = var.talos_version
}

data "talos_machine_configuration" "this" {
  for_each = toset(["controlplane", "worker"])

  cluster_name     = var.name
  cluster_endpoint = var.endpoint
  machine_type     = each.key
  machine_secrets  = talos_machine_secrets.this.machine_secrets
  talos_version    = var.talos_version
}

resource "talos_machine_configuration_apply" "controlplane" {
  for_each = toset(var.controlplane_ips)

  client_configuration        = talos_machine_secrets.this.client_configuration
  machine_configuration_input = data.talos_machine_configuration.this["controlplane"].machine_configuration
  node                        = each.value
  config_patches              = [local.install_patch]
}

resource "talos_machine_configuration_apply" "worker" {
  for_each = toset(var.worker_ips)

  client_configuration        = talos_machine_secrets.this.client_configuration
  machine_configuration_input = data.talos_machine_configuration.this["worker"].machine_configuration
  node                        = each.value
  config_patches              = [local.install_patch]
}

# Starts the cluster. It runs once, on the first control plane machine.
resource "talos_machine_bootstrap" "this" {
  depends_on = [talos_machine_configuration_apply.controlplane]

  client_configuration = talos_machine_secrets.this.client_configuration
  node                 = var.controlplane_ips[0]
}

resource "talos_cluster_kubeconfig" "this" {
  depends_on = [talos_machine_bootstrap.this]

  client_configuration = talos_machine_secrets.this.client_configuration
  node                 = var.controlplane_ips[0]
}

data "talos_client_configuration" "this" {
  cluster_name         = var.name
  client_configuration = talos_machine_secrets.this.client_configuration
  endpoints            = var.controlplane_ips
}

# The contract every cluster module keeps: a name and a kubeconfig.
output "name" {
  description = "Cluster name. Part of the contract every cluster module keeps."
  value       = var.name
}

output "kubeconfig" {
  description = "Kubeconfig for the cluster. Part of the contract every cluster module keeps."
  value       = talos_cluster_kubeconfig.this.kubeconfig_raw
  sensitive   = true
}

# For `talosctl`, the tool that looks after the machines themselves.
output "talosconfig" {
  description = "Configuration for talosctl, the tool that looks after the machines themselves."
  value       = data.talos_client_configuration.this.talos_config
  sensitive   = true
}
