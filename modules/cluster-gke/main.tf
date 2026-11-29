# A Kubernetes cluster on Google Cloud (GKE).
# Nodes have private addresses only and reach the internet through Cloud NAT.
# The project comes from the GOOGLE_PROJECT environment variable.

terraform {
  required_version = ">= 1.11"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "8.12.0"
    }
  }
}

provider "google" {
  region = var.region
}

variable "name" {
  description = "Cluster name. The network and the node service account are named after it."
  type        = string
}

variable "region" {
  description = "Google Cloud region, for example asia-south1. The cluster spreads over the zones of this region."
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

variable "node_machine_type" {
  description = "Machine type of the nodes."
  type        = string
  default     = "e2-standard-2"
}

variable "node_min_per_zone" {
  description = "Fewest nodes the autoscaler keeps in each zone."
  type        = number
  default     = 1
}

variable "node_max_per_zone" {
  description = "Most nodes the autoscaler may run in each zone."
  type        = number
  default     = 2
}

variable "deletion_protection" {
  description = "When true, the cluster cannot be destroyed until this is set to false and applied."
  type        = bool
  default     = true
}

variable "labels" {
  description = "Labels for the cluster."
  type        = map(string)
  default     = { managed-by = "aegis-infra" }
}

data "google_client_config" "current" {}

resource "google_compute_network" "this" {
  name                    = var.name
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "this" {
  name                     = var.name
  region                   = var.region
  network                  = google_compute_network.this.id
  ip_cidr_range            = "10.10.0.0/20"
  private_ip_google_access = true

  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = "10.20.0.0/14"
  }

  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = "10.24.0.0/20"
  }
}

# Private nodes have no public address, so outbound traffic goes through NAT.
resource "google_compute_router" "this" {
  name    = var.name
  region  = var.region
  network = google_compute_network.this.id
}

resource "google_compute_router_nat" "this" {
  name                               = var.name
  region                             = var.region
  router                             = google_compute_router.this.name
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
}

# Nodes run as their own service account with only what a node needs,
# not as the project's default account, which can do far more.
resource "google_service_account" "nodes" {
  account_id   = "${var.name}-nodes"
  display_name = "Nodes of the ${var.name} cluster"
}

resource "google_project_iam_member" "nodes" {
  project = data.google_client_config.current.project
  role    = "roles/container.defaultNodeServiceAccount"
  member  = "serviceAccount:${google_service_account.nodes.email}"
}

resource "google_container_cluster" "this" {
  name                = var.name
  location            = var.region
  network             = google_compute_network.this.id
  subnetwork          = google_compute_subnetwork.this.id
  deletion_protection = var.deletion_protection
  resource_labels     = var.labels
  datapath_provider   = "ADVANCED_DATAPATH" # Cilium-based, with network policy built in

  # shortcut: GKE 1.36.4 and newer can start with no default node pool, and then these two lines go.
  # They stay for now because the provider marks the first one deprecated but older GKE versions still need it.
  remove_default_node_pool = true
  initial_node_count       = 1

  release_channel {
    channel = "REGULAR"
  }

  ip_allocation_policy {
    cluster_secondary_range_name  = "pods"
    services_secondary_range_name = "services"
  }

  private_cluster_config {
    enable_private_nodes    = true
    enable_private_endpoint = false
    master_ipv4_cidr_block  = "172.16.0.0/28"
  }

  master_authorized_networks_config {
    dynamic "cidr_blocks" {
      for_each = var.api_allowed_cidrs
      content {
        cidr_block = cidr_blocks.value
      }
    }
  }

  # No client certificates. Everyone signs in with their Google identity.
  master_auth {
    client_certificate_config {
      issue_client_certificate = false
    }
  }

  # Pods get their own cloud identity, so no cloud keys are stored in the cluster.
  workload_identity_config {
    workload_pool = "${data.google_client_config.current.project}.svc.id.goog"
  }
}

resource "google_container_node_pool" "main" {
  name     = "main"
  location = var.region
  cluster  = google_container_cluster.this.name

  autoscaling {
    min_node_count = var.node_min_per_zone
    max_node_count = var.node_max_per_zone
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  node_config {
    machine_type    = var.node_machine_type
    image_type      = "COS_CONTAINERD"
    service_account = google_service_account.nodes.email
    oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]
    metadata        = { disable-legacy-endpoints = "true" }

    shielded_instance_config {
      enable_secure_boot          = true
      enable_integrity_monitoring = true
    }

    workload_metadata_config {
      mode = "GKE_METADATA"
    }
  }
}

# The contract every cluster module keeps: a name and a kubeconfig.
output "name" {
  description = "Cluster name. Part of the contract every cluster module keeps."
  value       = google_container_cluster.this.name
}

output "kubeconfig" {
  description = "Kubeconfig for the cluster. Part of the contract every cluster module keeps."
  sensitive   = true
  depends_on  = [google_container_node_pool.main]

  value = yamlencode({
    apiVersion      = "v1"
    kind            = "Config"
    current-context = var.name
    clusters = [{
      name = var.name
      cluster = {
        server                     = "https://${google_container_cluster.this.endpoint}"
        certificate-authority-data = google_container_cluster.this.master_auth[0].cluster_ca_certificate
      }
    }]
    contexts = [{ name = var.name, context = { cluster = var.name, user = var.name } }]
    users = [{
      name = var.name
      user = {
        exec = {
          apiVersion         = "client.authentication.k8s.io/v1beta1"
          command            = "gke-gcloud-auth-plugin"
          interactiveMode    = "Never"
          provideClusterInfo = true
        }
      }
    }]
  })
}
