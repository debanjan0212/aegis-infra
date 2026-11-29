# A Kubernetes cluster on Azure (AKS).
# Sign-in is through Microsoft Entra ID only. The cluster has no local admin password.
# The subscription comes from the ARM_SUBSCRIPTION_ID environment variable.

terraform {
  required_version = ">= 1.11"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "5.15.0"
    }
  }
}

provider "azurerm" {
  features {}
}

variable "name" {
  description = "Cluster name. The resource group is named after it."
  type        = string
}

variable "location" {
  description = "Azure region, for example centralindia."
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
  description = "Kubernetes version. Leave empty for the AKS default."
  type        = string
  default     = null
}

variable "sku_tier" {
  description = "Free has no uptime guarantee and suits dev. Use Standard for anything customers depend on."
  type        = string
  default     = "Free"
}

variable "node_vm_size" {
  description = "VM size of the nodes."
  type        = string
  default     = "Standard_D2s_v5"
}

variable "node_min" {
  description = "Fewest nodes the autoscaler keeps."
  type        = number
  default     = 2
}

variable "node_max" {
  description = "Most nodes the autoscaler may add."
  type        = number
  default     = 4
}

variable "kubelogin_mode" {
  description = "How kubelogin signs in: azurecli for a person, workloadidentity or spn for a pipeline."
  type        = string
  default     = "azurecli"
}

variable "tags" {
  description = "Tags for every resource."
  type        = map(string)
  default     = {}
}

data "azurerm_client_config" "current" {}

resource "azurerm_resource_group" "this" {
  name     = "${var.name}-rg"
  location = var.location
  tags     = var.tags
}

resource "azurerm_kubernetes_cluster" "this" {
  name                = var.name
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  dns_prefix          = var.name
  kubernetes_version  = var.kubernetes_version
  sku_tier            = var.sku_tier
  tags                = var.tags

  # Who may sign in, and how.
  local_account_disabled            = true
  role_based_access_control_enabled = true
  run_command_enabled               = false

  azure_active_directory_role_based_access_control {
    azure_rbac_enabled = true
    tenant_id          = data.azurerm_client_config.current.tenant_id
  }

  api_server_access_profile {
    authorized_ip_ranges = var.api_allowed_cidrs
  }

  # Pods get their own cloud identity, so no cloud keys are stored in the cluster.
  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  azure_policy_enabled      = true
  automatic_upgrade_channel = "patch"
  node_os_upgrade_channel   = "NodeImage"

  identity {
    type = "SystemAssigned"
  }

  default_node_pool {
    name                        = "system"
    vm_size                     = var.node_vm_size
    os_sku                      = "AzureLinux"
    auto_scaling_enabled        = true
    min_count                   = var.node_min
    max_count                   = var.node_max
    temporary_name_for_rotation = "systemtmp"
  }

  # Nodes come from the pool above and its autoscaler. "Auto" would hand node choice to Azure instead.
  node_provisioning_profile {
    mode = "Manual"
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = "cilium"
    network_policy      = "cilium"
  }

  lifecycle {
    ignore_changes = [default_node_pool[0].node_count] # the autoscaler owns the node count
  }
}

# Whoever runs this becomes cluster admin through Azure RBAC, so the platform step can install Argo CD.
resource "azurerm_role_assignment" "deployer_admin" {
  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = data.azurerm_client_config.current.object_id
}

# The contract every cluster module keeps: a name and a kubeconfig.
output "name" {
  description = "Cluster name. Part of the contract every cluster module keeps."
  value       = azurerm_kubernetes_cluster.this.name
}

output "kubeconfig" {
  description = "Kubeconfig for the cluster. Part of the contract every cluster module keeps."
  sensitive   = true
  depends_on  = [azurerm_role_assignment.deployer_admin]

  value = yamlencode({
    apiVersion      = "v1"
    kind            = "Config"
    current-context = var.name
    clusters = [{
      name = var.name
      cluster = {
        server                     = azurerm_kubernetes_cluster.this.kube_config[0].host
        certificate-authority-data = azurerm_kubernetes_cluster.this.kube_config[0].cluster_ca_certificate
      }
    }]
    contexts = [{ name = var.name, context = { cluster = var.name, user = var.name } }]
    users = [{
      name = var.name
      user = {
        exec = {
          apiVersion      = "client.authentication.k8s.io/v1"
          command         = "kubelogin"
          interactiveMode = "Never"
          # The long id is Microsoft's public id for the AKS sign-in service. It is the same for every cluster.
          args = ["get-token", "--login", var.kubelogin_mode, "--server-id", "6dae42f8-4368-4678-94ff-3960e28e3630"]
        }
      }
    }]
  })
}

output "oidc_issuer_url" {
  description = "Address that issues the cluster's identity tokens. Needed when pods get cloud identities."
  value       = azurerm_kubernetes_cluster.this.oidc_issuer_url
}
