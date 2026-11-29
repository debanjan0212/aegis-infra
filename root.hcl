# Shared by every unit under live/. It decides two things for all of them:
# where the state file is kept, and that it is always encrypted.

locals {
  target = read_terragrunt_config(find_in_parent_folders("target.hcl")).locals
  key    = "${path_relative_to_include()}/tofu.tfstate" # for example live/dev/azure/cluster/tofu.tfstate

  # One entry per kind of state storage. A target picks one by name in its target.hcl.
  backends = {
    local = {
      path = "${get_parent_terragrunt_dir()}/.state/${local.key}"
    }
    azurerm = {
      resource_group_name  = get_env("AEGIS_STATE_RESOURCE_GROUP", "")
      storage_account_name = get_env("AEGIS_STATE_STORAGE_ACCOUNT", "")
      container_name       = "tfstate"
      key                  = local.key
      use_azuread_auth     = true
    }
    gcs = {
      bucket = get_env("AEGIS_STATE_BUCKET", "")
      prefix = dirname(local.key)
      # Used only when Terragrunt creates the bucket on the first run.
      project  = get_env("GOOGLE_PROJECT", "")
      location = try(local.target.region, "")
    }
    s3 = {
      bucket       = get_env("AEGIS_STATE_BUCKET", "")
      key          = local.key
      region       = try(local.target.region, "")
      encrypt      = true
      use_lockfile = true
    }
  }

  # Stands in for a real kubeconfig so `plan` and `validate` work before the cluster exists.
  mock_kubeconfig = yamlencode({
    clusters = [{ name = "mock", cluster = { server = "https://mock.invalid", "certificate-authority-data" = base64encode("mock") } }]
    users    = [{ name = "mock", user = {} }]
  })
}

remote_state {
  backend = local.target.backend
  config  = local.backends[local.target.backend]

  generate = {
    path      = "backend.tf"
    if_exists = "overwrite"
  }
}

# The state holds cluster certificates and keys, so it is encrypted before it is written anywhere.
# The passphrase comes from the TF_VAR_state_passphrase environment variable and is never stored.
generate "encryption" {
  path      = "encryption.tf"
  if_exists = "overwrite"
  contents  = <<-EOT
    variable "state_passphrase" {
      description = "Encrypts the state and plan files. At least 16 characters."
      type        = string
      sensitive   = true
    }

    terraform {
      encryption {
        key_provider "pbkdf2" "passphrase" {
          passphrase = var.state_passphrase
        }

        method "aes_gcm" "default" {
          keys = key_provider.pbkdf2.passphrase
        }

        state {
          method   = method.aes_gcm.default
          enforced = true
        }

        plan {
          method   = method.aes_gcm.default
          enforced = true
        }
      }
    }
  EOT
}
