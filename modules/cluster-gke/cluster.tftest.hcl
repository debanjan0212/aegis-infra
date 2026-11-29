mock_provider "google" {
  mock_data "google_client_config" {
    defaults = {
      project = "aegis-test-project"
    }
  }
}

variables {
  name              = "aegis-test"
  region            = "asia-south1"
  api_allowed_cidrs = ["203.0.113.4/32"]
}

run "is_locked_down_and_keeps_the_contract" {
  assert {
    condition     = google_container_cluster.this.private_cluster_config[0].enable_private_nodes
    error_message = "Nodes must have private addresses only."
  }

  assert {
    condition     = google_container_cluster.this.workload_identity_config[0].workload_pool == "aegis-test-project.svc.id.goog"
    error_message = "Workload identity must be on."
  }

  assert {
    condition     = [for b in google_container_cluster.this.master_authorized_networks_config[0].cidr_blocks : b.cidr_block] == ["203.0.113.4/32"]
    error_message = "The API must be reachable only from the listed ranges."
  }

  assert {
    condition     = output.name == "aegis-test" && yamldecode(output.kubeconfig).users[0].user.exec.command == "gke-gcloud-auth-plugin"
    error_message = "Every cluster module must output name and kubeconfig, and on GKE the kubeconfig signs in with the gcloud plugin."
  }
}

run "refuses_an_api_open_to_the_internet" {
  command = plan

  variables {
    api_allowed_cidrs = ["0.0.0.0/0"]
  }

  expect_failures = [var.api_allowed_cidrs]
}
