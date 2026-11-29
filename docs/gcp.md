# Runbook: a cluster on Google Cloud (GKE)

Not run against a real project yet. The module is checked against the real Google provider and tested with a pretend one. Expect to fix small things on the first real run, and please report them.

It costs money from the minute the cluster exists until you destroy it.

## What you get

- A network `aegis-dev` with one subnet in `asia-south1`, and Cloud NAT for outbound traffic
- GKE cluster `aegis-dev` across the region's zones: 1 to 2 `e2-standard-2` nodes in each zone, so 3 nodes to start
- Nodes with private addresses only, Shielded VM on, running as their own small service account
- The Kubernetes API reachable only from the IP ranges you list, and no client certificates
- Workload identity on, so pods can get Google Cloud access without stored keys
- Argo CD installed

Change the name or region in `live/dev/gcp/target.hcl`. Change sizes by adding inputs in `live/dev/gcp/cluster/terragrunt.hcl` (the names are at the top of `modules/cluster-gke/main.tf`).

## Before you start

1. Do the laptop runbook in the [README](../README.md) once, so the tools and the passphrase are in place.

2. Install the [gcloud CLI](https://cloud.google.com/sdk/docs/install), then the sign-in plugin for kubectl: `gcloud components install gke-gcloud-auth-plugin`.

3. Check your access. Owner on the project is the simple way. Without it you need Kubernetes Engine Admin, Compute Network Admin, Service Account Admin, Project IAM Admin and Storage Admin.

4. Sign in, choose the project and switch on the services it uses.

   ```bash
   gcloud auth login
   gcloud auth application-default login
   export GOOGLE_PROJECT=<your project id>
   gcloud services enable container.googleapis.com compute.googleapis.com \
     iam.googleapis.com cloudresourcemanager.googleapis.com --project "$GOOGLE_PROJECT"
   ```

5. Say which IP ranges may reach the Kubernetes API. This line allows only the address you are on now. Separate several ranges with commas.

   ```bash
   export AEGIS_API_ALLOWED_CIDRS="$(curl -s https://checkip.amazonaws.com)/32"
   ```

6. Choose a name for the bucket that keeps the state file. It must be unique in all of Google Cloud. Save the name.

   ```bash
   export AEGIS_STATE_BUCKET=<your unique bucket name>
   ```

7. Set the passphrase, as in the README: `export TF_VAR_state_passphrase=...`

Every new terminal needs the exports from steps 4 to 7 again.

## Do it

```bash
make plan TARGET=dev/gcp                              # read it: 8 resources for the cluster, 1 for the platform
TG_BACKEND_BOOTSTRAP=true make apply TARGET=dev/gcp   # type yes; about 15 minutes
```

`TG_BACKEND_BOOTSTRAP=true` lets Terragrunt create the state bucket. It is needed on the first run only. If `make plan` complains that the bucket does not exist, add it to that command too.

## After

1. Connect.

   ```bash
   make kubeconfig TARGET=dev/gcp
   export KUBECONFIG="$PWD/kubeconfig-dev-gcp.yaml"
   kubectl get nodes
   ```

   `kubectl` signs in through the gcloud plugin with your `gcloud auth login`. Nothing secret is in the kubeconfig file.

2. Open Argo CD the same way as in the README.

3. Give someone else access: grant them a Kubernetes Engine role on the project.

4. Remove it when you are done, or it keeps costing money.

   ```bash
   make destroy TARGET=dev/gcp
   ```

   The state bucket stays. Delete it in the console only when you will not use this target again.

For a production copy, remove the `deletion_protection = false` line from the cluster inputs. Google Cloud then refuses to delete the cluster until that is set back to false and applied.

## If something goes wrong

| What you see | Fix |
|---|---|
| `api_allowed_cidrs` ... `is refused` or an empty list | Set `AEGIS_API_ALLOWED_CIDRS` (step 5) |
| `API ... has not been used in project` | Run the `gcloud services enable` line from step 4 and wait a minute |
| `bucket doesn't exist` | Add `TG_BACKEND_BOOTSTRAP=true` in front of the command |
| `gke-gcloud-auth-plugin: command not found` | `gcloud components install gke-gcloud-auth-plugin` |
| `kubectl` hangs or times out | Your IP changed. Set `AEGIS_API_ALLOWED_CIDRS` again and `make apply TARGET=dev/gcp` |
| A quota error | Ask for more quota in that region, or lower `node_max_per_zone` in the inputs |
