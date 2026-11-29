include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

terraform {
  source = "${get_repo_root()}/modules/cluster-gke"
}

# The IP ranges allowed to reach the Kubernetes API are yours, so they come from your shell and not from this file.
inputs = {
  name              = include.root.locals.target.name
  region            = include.root.locals.target.region
  api_allowed_cidrs = compact(split(",", get_env("AEGIS_API_ALLOWED_CIDRS", "")))

  # A dev cluster must be easy to remove. Leave this line out of a production target.
  deletion_protection = false
}
