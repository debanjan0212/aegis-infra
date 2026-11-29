mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      tenant_id = "00000000-0000-0000-0000-000000000001"
      object_id = "00000000-0000-0000-0000-000000000002"
    }
  }

  mock_resource "azurerm_kubernetes_cluster" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/aegis-test-rg/providers/Microsoft.ContainerService/managedClusters/aegis-test"
      kube_config = [{
        host                   = "https://aegis-test.example.invalid:443"
        cluster_ca_certificate = "Y2E="
        client_certificate     = ""
        client_key             = ""
        username               = ""
        password               = ""
      }]
    }
  }
}

variables {
  name              = "aegis-test"
  location          = "centralindia"
  api_allowed_cidrs = ["203.0.113.4/32"]
}

run "is_locked_down_and_keeps_the_contract" {
  assert {
    condition     = azurerm_kubernetes_cluster.this.local_account_disabled && azurerm_kubernetes_cluster.this.workload_identity_enabled
    error_message = "Local accounts must be off and workload identity on."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.api_server_access_profile[0].authorized_ip_ranges == toset(["203.0.113.4/32"])
    error_message = "The API must be reachable only from the listed ranges."
  }

  assert {
    condition     = output.name == "aegis-test" && yamldecode(output.kubeconfig).users[0].user.exec.command == "kubelogin"
    error_message = "Every cluster module must output name and kubeconfig, and on AKS the kubeconfig signs in with kubelogin."
  }
}

run "refuses_an_api_open_to_the_internet" {
  command = plan

  variables {
    api_allowed_cidrs = ["0.0.0.0/0"]
  }

  expect_failures = [var.api_allowed_cidrs]
}
