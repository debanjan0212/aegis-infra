# aegis-infra

Creates a Kubernetes cluster and puts Argo CD on it. The same steps work on your laptop, on your own machines, on Azure, on Google Cloud and on AWS.

![ci](https://github.com/debanjan0212/aegis-infra/actions/workflows/ci.yml/badge.svg) ![security](https://github.com/debanjan0212/aegis-infra/actions/workflows/security.yml/badge.svg)

```text
  cluster module, one per place            platform module, one for all
  kind | bare metal | AKS | GKE | EKS  --kubeconfig-->  Argo CD  -->  everything else, from Git
```

Every cluster module gives back the same two things: a name and a kubeconfig. The platform module needs only that kubeconfig, so it does not care where the cluster runs. That is the whole design.

Built with OpenTofu 1.13 and Terragrunt 1.2.

## Pick where it runs

| Where | `TARGET` | Costs money | Runbook |
|---|---|---|---|
| Your laptop (kind, in Docker) | `local/kind` | No | This page |
| Your own machines (Talos Linux) | `dev/baremetal` | No | [docs/baremetal.md](docs/baremetal.md) |
| Azure (AKS) | `dev/azure` | Yes | [docs/azure.md](docs/azure.md) |
| Google Cloud (GKE) | `dev/gcp` | Yes | [docs/gcp.md](docs/gcp.md) |
| AWS (EKS) | `dev/aws` | Yes | [docs/aws.md](docs/aws.md) |

Start with the laptop. It is free, takes about five minutes, and every other target follows the same three stages.

## Runbook: a cluster on your laptop

### Before you start

1. Install the tools.

   | Tool | Version | Check |
   |---|---|---|
   | Docker, running, with about 4 GB of memory free | any recent | `docker ps` |
   | OpenTofu | 1.13.10 | `tofu version` |
   | Terragrunt | 1.2.3 | `terragrunt --version` |
   | kubectl | any recent | `kubectl version --client` |
   | make, git, openssl | any | `make --version` |

   On a Mac: `brew install opentofu terragrunt kubectl`. A newer patch version is fine.

2. Get the code.

   ```bash
   git clone https://github.com/debanjan0212/aegis-infra
   cd aegis-infra
   ```

3. Make a passphrase and save it in your password manager.

   ```bash
   export TF_VAR_state_passphrase="$(openssl rand -hex 24)"
   echo "$TF_VAR_state_passphrase"
   ```

   OpenTofu records what it created in a state file. That file holds the cluster's keys, so it is encrypted with this passphrase. Set the same passphrase in every new terminal. If you lose it, OpenTofu can no longer read the state or manage what it built.

### Do it

```bash
make plan     # shows what will be created and changes nothing
make apply    # type yes when asked; about 3 minutes
```

`make apply` runs two steps in order. `cluster` creates a kind cluster named `aegis-local` with one control plane node and one worker. `platform` installs Argo CD on it.

### After

1. Connect to the cluster.

   ```bash
   make kubeconfig              # writes kubeconfig-local-kind.yaml and prints an export line
   export KUBECONFIG="$PWD/kubeconfig-local-kind.yaml"
   kubectl get nodes            # two nodes, both Ready
   kubectl -n argocd get pods   # all Running
   ```

2. Open Argo CD.

   ```bash
   kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
   kubectl -n argocd port-forward svc/argocd-server 8080:443
   ```

   Go to https://localhost:8080, accept the browser's certificate warning, and sign in as `admin` with the password printed above.

3. Change something later. Edit the files, then `make plan` and `make apply` again. Only the difference is applied.

4. Remove it.

   ```bash
   make destroy   # type yes when asked
   ```

### If something goes wrong

| What you see | Why | Fix |
|---|---|---|
| `No value for required variable` ... `state_passphrase` | The passphrase is not set in this terminal | Run the `export TF_VAR_state_passphrase=...` line again with your saved passphrase |
| `decryption failed` | The passphrase is not the one the state was written with | Use the saved one |
| `Cannot connect to the Docker daemon` | Docker is not running | Start Docker, then `make apply` |
| `Error locating chart` | No route to `argoproj.github.io` | Check your internet or proxy, then `make apply` |
| `Unauthorized` or `403` in the platform step on a cloud | The cloud has not finished giving you access to the new cluster | Wait a minute, then `make apply` again |

## Run it somewhere else

Each page below has the same three stages for its target. The commands are the same, with `TARGET` added:

```bash
make plan    TARGET=dev/azure
make apply   TARGET=dev/azure
make destroy TARGET=dev/azure
```

A cloud cluster costs money from the minute it exists until you destroy it.

To add another environment, copy a target folder (for example `live/dev/azure` to `live/prod/azure`) and change the name in its `target.hcl`.

## How it is built

```text
modules/cluster-kind        a cluster in Docker
modules/cluster-baremetal   a cluster on your machines, with Talos Linux
modules/cluster-aks         a cluster on Azure
modules/cluster-gke         a cluster on Google Cloud
modules/cluster-eks         a cluster on AWS, with its own network
modules/platform            Argo CD, on any of the above
live/<env>/<target>/        one folder per real cluster: target.hcl, cluster/, platform/
root.hcl                    where state is kept, and that it is always encrypted
scripts/install-tools.sh    the pinned tool versions CI installs
Makefile                    every command
```

- Each module is one `main.tf` that reads top to bottom, with a test file next to it.
- State is kept per step (`cluster`, `platform`), so a mistake in one cannot damage the other. Local targets keep it in `.state/`. Cloud targets keep it in that cloud's storage.
- Every state and plan file is encrypted before it is written.
- Provider versions are pinned exactly, and their checksums are in the lock files in `modules/`.
- The cloud modules refuse an API open to `0.0.0.0/0`, switch off local admin accounts and client certificates, and give pods their own cloud identity.

## Check your changes

`make check` needs tflint 0.66.0 and Trivy 0.76.2 as well.

```bash
make check   # lint, test and scan: all three below
make lint    # formatting, Terragrunt files, each target's inputs against its module
make test    # every module, with pretend providers. Touches no cloud and costs nothing
make scan    # risky cloud and cluster settings
make lock    # after changing a provider version: refresh the lock files
```

CI runs the same checks on every pull request. It then builds a real kind cluster, checks that the state file is encrypted and Argo CD is running, and removes it.

## Not here yet

- DNS, certificates, the gateway, Keycloak and the apps. Argo CD installs those from the `aegis-deploy` repository.
- A real apply on bare metal, AKS, GKE or EKS. Only kind has been created for real so far. The other four are checked against the real provider schemas, tested with pretend providers and scanned, but nobody has run them against real machines or a real account yet.
- State encryption with a cloud key service in place of a passphrase.

See [SECURITY.md](SECURITY.md) for what is enforced and which scanner findings are accepted on purpose.
