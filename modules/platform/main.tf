# What every cluster gets, whichever cloud or machine it runs on: Argo CD.
# From here on Argo CD installs everything else from Git (see the aegis-deploy repository).
#
# The only thing this module needs to know about the cluster is its kubeconfig.
# That is what keeps it the same for kind, bare metal, AKS, GKE and EKS.

terraform {
  required_version = ">= 1.11"
  required_providers {
    helm = {
      source  = "hashicorp/helm"
      version = "3.3.0"
    }
  }
}

variable "kubeconfig" {
  description = "The kubeconfig output of any cluster module."
  type        = string
  sensitive   = true
}

variable "argocd_chart_version" {
  description = "Version of the argo-cd Helm chart."
  type        = string
  default     = "10.20.0"
}

locals {
  kubeconfig = yamldecode(var.kubeconfig)
  cluster    = local.kubeconfig.clusters[0].cluster
  user       = local.kubeconfig.users[0].user

  # A kubeconfig signs in one of two ways. kind and bare metal carry a client certificate.
  # The clouds run a command that fetches a short-lived token, and not all of them pass arguments to it.
  exec = can(local.user.exec.command) ? {
    api_version = local.user.exec.apiVersion
    command     = local.user.exec.command
    args        = try(local.user.exec.args, [])
  } : null
}

provider "helm" {
  kubernetes = {
    host                   = local.cluster.server
    cluster_ca_certificate = base64decode(local.cluster["certificate-authority-data"])
    client_certificate     = try(base64decode(local.user["client-certificate-data"]), null)
    client_key             = try(base64decode(local.user["client-key-data"]), null)
    exec                   = local.exec
  }
}

resource "helm_release" "argocd" {
  name             = "argocd"
  namespace        = "argocd"
  create_namespace = true
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = var.argocd_chart_version
  wait             = true
  timeout          = 600

  values = [yamlencode({
    # Sign-in will come from Keycloak over OIDC, so the bundled Dex is not needed.
    dex           = { enabled = false }
    notifications = { enabled = false }

    # The chart pulls Redis from Amazon's public registry, which answers "429 Too Many Requests"
    # to shared addresses such as CI runners. It is the same official image on Docker Hub.
    # The tag is left to the chart, so it moves with chart upgrades.
    redis = { image = { repository = "docker.io/library/redis" } }
  })]
}

# How this module signs in to the cluster. Handy when a plan fails with "Unauthorized".
output "signs_in_with" {
  description = "How this module signs in to the cluster. Handy when a plan fails with Unauthorized."
  value       = nonsensitive(local.exec == null ? "client certificate" : "command: ${local.exec.command}")
}
