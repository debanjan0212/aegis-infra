mock_provider "helm" {}

# Shaped like what kind and bare metal return: a client certificate.
run "accepts_a_certificate_kubeconfig" {
  command = plan

  variables {
    kubeconfig = yamlencode({
      clusters = [{ name = "c", cluster = { server = "https://127.0.0.1:6443", "certificate-authority-data" = base64encode("ca") } }]
      users    = [{ name = "u", user = { "client-certificate-data" = base64encode("cert"), "client-key-data" = base64encode("key") } }]
    })
  }

  assert {
    condition     = helm_release.argocd.namespace == "argocd" && helm_release.argocd.version == "10.20.0"
    error_message = "Argo CD must go in the argocd namespace at the pinned chart version."
  }

  assert {
    condition     = output.signs_in_with == "client certificate"
    error_message = "A kubeconfig with a client certificate must sign in with it."
  }
}

# Shaped like what the clouds return: a command that fetches a token.
run "accepts_an_exec_kubeconfig" {
  command = plan

  variables {
    kubeconfig = yamlencode({
      clusters = [{ name = "c", cluster = { server = "https://example.invalid", "certificate-authority-data" = base64encode("ca") } }]
      users    = [{ name = "u", user = { exec = { apiVersion = "client.authentication.k8s.io/v1", command = "aws", args = ["eks", "get-token"] } } }]
    })
  }

  assert {
    condition     = output.signs_in_with == "command: aws"
    error_message = "A kubeconfig with an exec section must sign in by running its command."
  }
}

# GKE's plugin takes no arguments. An earlier version of this module dropped the whole exec section in that case.
run "accepts_an_exec_kubeconfig_without_arguments" {
  command = plan

  variables {
    kubeconfig = yamlencode({
      clusters = [{ name = "c", cluster = { server = "https://example.invalid", "certificate-authority-data" = base64encode("ca") } }]
      users    = [{ name = "u", user = { exec = { apiVersion = "client.authentication.k8s.io/v1beta1", command = "gke-gcloud-auth-plugin" } } }]
    })
  }

  assert {
    condition     = output.signs_in_with == "command: gke-gcloud-auth-plugin"
    error_message = "An exec section without args must still be used."
  }
}
