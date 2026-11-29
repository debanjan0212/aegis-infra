mock_provider "kind" {}

variables {
  name = "aegis-test"
}

run "one_control_plane_plus_workers" {
  command = plan

  variables {
    workers = 2
  }

  assert {
    condition     = length(kind_cluster.this.kind_config[0].node) == 3
    error_message = "Expected 1 control plane node and 2 workers."
  }
}

run "keeps_the_contract" {
  assert {
    condition     = output.name == "aegis-test" && output.kubeconfig != ""
    error_message = "Every cluster module must output name and kubeconfig."
  }
}
