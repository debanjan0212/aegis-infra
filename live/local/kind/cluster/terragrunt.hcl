include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

terraform {
  source = "${get_repo_root()}/modules/cluster-kind"
}

inputs = {
  name = include.root.locals.target.name
}
