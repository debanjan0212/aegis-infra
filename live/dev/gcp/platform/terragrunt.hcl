# The same file for every target: take the cluster's kubeconfig and install the platform on it.

include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

terraform {
  source = "${get_repo_root()}/modules/platform"
}

dependency "cluster" {
  config_path = "../cluster"

  mock_outputs                            = { kubeconfig = include.root.locals.mock_kubeconfig }
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
}

inputs = {
  kubeconfig = dependency.cluster.outputs.kubeconfig
}
