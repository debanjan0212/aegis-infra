include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

terraform {
  source = "${get_repo_root()}/modules/cluster-baremetal"
}

# The machines are yours, so their addresses come from your shell and not from this file.
inputs = {
  name             = include.root.locals.target.name
  endpoint         = get_env("AEGIS_BM_ENDPOINT", "")
  controlplane_ips = compact(split(",", get_env("AEGIS_BM_CONTROLPLANE_IPS", "")))
  worker_ips       = compact(split(",", get_env("AEGIS_BM_WORKER_IPS", "")))
}
