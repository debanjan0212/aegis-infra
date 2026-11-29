# Security

## Report a problem

Use "Report a vulnerability" on this repository's Security tab. That opens a private report that only the maintainer can see. Please do not open a public issue for a security problem.

## What is enforced

In the code:

- The state and plan files are always encrypted, on every target. A run without the passphrase stops.
- The cloud modules refuse `0.0.0.0/0` as an allowed range for the Kubernetes API, and refuse an empty list.
- AKS has no local admin account. GKE issues no client certificates. Sign-in goes through the cloud's own identity service.
- GKE nodes have private addresses only. EKS nodes sit in private subnets. Public subnets do not hand out public IPs.
- EKS encrypts Kubernetes Secrets with its own key, which rotates.
- Pods can get a cloud identity on AKS and GKE, so no cloud keys need to be stored in the cluster.
- No account id, bucket name or IP range is written in this repository. They come from your shell.

In the supply chain:

- Provider versions are pinned exactly, and the lock files in `modules/` hold their checksums.
- CI installs OpenTofu, Terragrunt and tflint by version and checks each download against a SHA-256 written in `scripts/install-tools.sh`.
- Every GitHub Action and the shared security workflow are pinned to a full commit.

On every pull request:

- `ci` tests every module and builds a real kind cluster, including a check that the state on disk is not readable.
- `security` runs the shared checks from `aegis-pipelines`: zizmor on the workflows, gitleaks over the full history, Trivy on the config and CodeQL.

## Scanner findings accepted on purpose

Trivy fails the build on anything high or critical. One critical finding is switched off in the code, with the reason next to it:

| Finding | Where | Why it is accepted |
|---|---|---|
| AWS-0040, public cluster access | `modules/cluster-eks` | The API has a public address, but only the IP ranges you list can reach it, and `0.0.0.0/0` is refused. AKS and GKE work the same way. Going fully private needs a VPN or a bastion |

These lower findings are left open for the dev targets. Each one adds cost or needs something this repository does not create yet:

| Finding | What it wants |
|---|---|
| AWS-0178, GCP-0029, GCP-0076 | Network flow logs |
| AZU-0040 | Cluster logs to a Log Analytics workspace. Logs will go to the family's own observability stack |
| AZU-0065 | A fully private AKS API. Same reasoning as AWS-0040 |
| AZU-0067 | Disks encrypted with your own key in place of Azure's |

Close them before a production target.

## What is not covered yet

- The four targets other than kind have not been applied for real. See "Not here yet" in the README.
- State is encrypted with a passphrase. A cloud key service would remove the need to share one.
- On bare metal the state is a local file. Back it up with the passphrase.
- On EKS, one NAT gateway serves both zones. The code marks this as a shortcut.
- Branch protection on `main` is set in the repository settings by the owner, not from code.
