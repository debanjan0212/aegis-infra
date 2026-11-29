# Changelog

## 0.1.0 (not tagged yet)

- One contract for every cluster: `name` and `kubeconfig`
- Cluster modules for kind, bare metal with Talos Linux, AKS, GKE and EKS
- Platform module that installs Argo CD on any of them
- Terragrunt layout with one state file per step, always encrypted
- CI that tests every module and builds a real kind cluster
