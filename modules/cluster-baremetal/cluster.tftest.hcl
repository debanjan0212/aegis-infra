mock_provider "talos" {}

variables {
  name             = "aegis-test"
  endpoint         = "https://10.0.0.10:6443"
  controlplane_ips = ["10.0.0.11", "10.0.0.12", "10.0.0.13"]
  worker_ips       = ["10.0.0.21", "10.0.0.22"]
}

run "configures_every_machine_and_keeps_the_contract" {
  assert {
    condition     = length(talos_machine_configuration_apply.controlplane) == 3 && length(talos_machine_configuration_apply.worker) == 2
    error_message = "Every listed machine must get its configuration."
  }

  assert {
    condition     = output.name == "aegis-test" && output.kubeconfig != ""
    error_message = "Every cluster module must output name and kubeconfig."
  }
}

run "refuses_an_even_number_of_control_planes" {
  command = plan

  variables {
    controlplane_ips = ["10.0.0.11", "10.0.0.12"]
  }

  expect_failures = [var.controlplane_ips]
}
