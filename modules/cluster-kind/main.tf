# A Kubernetes cluster on this machine, made of Docker containers (kind).
# For laptops and CI. It needs Docker and nothing else.

terraform {
  required_version = ">= 1.11"
  required_providers {
    kind = {
      source  = "tehcyx/kind"
      version = "0.13.0"
    }
  }
}

variable "name" {
  description = "Cluster name."
  type        = string
}

variable "workers" {
  description = "Worker nodes next to the one control plane node."
  type        = number
  default     = 1
}

variable "node_image" {
  description = "kindest/node image. Leave empty to use the image this provider version ships with."
  type        = string
  default     = null
}

resource "kind_cluster" "this" {
  name            = var.name
  node_image      = var.node_image
  wait_for_ready  = true
  kubeconfig_path = "${path.module}/kubeconfig.yaml" # kind insists on writing one; the output below is what callers use

  kind_config {
    kind        = "Cluster"
    api_version = "kind.x-k8s.io/v1alpha4"

    node {
      role = "control-plane"
    }

    dynamic "node" {
      for_each = range(var.workers)
      content {
        role = "worker"
      }
    }
  }
}

# The contract every cluster module keeps: a name and a kubeconfig.
output "name" {
  description = "Cluster name. Part of the contract every cluster module keeps."
  value       = kind_cluster.this.name
}

output "kubeconfig" {
  description = "Kubeconfig for the cluster. Part of the contract every cluster module keeps."
  value       = kind_cluster.this.kubeconfig
  sensitive   = true
}
