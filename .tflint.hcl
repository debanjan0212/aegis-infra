# Lint rules for every module. The "all" preset also asks for descriptions, types and pinned versions.
plugin "terraform" {
  enabled = true
  preset  = "all"
}

# Each module is one main.tf on purpose: short enough to read top to bottom.
rule "terraform_standard_module_structure" {
  enabled = false
}
