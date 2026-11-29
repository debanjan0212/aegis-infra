# Runbook: a cluster on Azure (AKS)

Not run against a real subscription yet. The module is checked against the real Azure provider and tested with a pretend one. Expect to fix small things on the first real run, and please report them.

It costs money from the minute the cluster exists until you destroy it.

## What you get

- Resource group `aegis-dev-rg` in `centralindia`
- AKS cluster `aegis-dev`: 2 to 4 `Standard_D2s_v5` nodes on Azure Linux, Cilium networking with network policy
- Sign-in through Microsoft Entra ID only, with no local admin account
- The Kubernetes API reachable only from the IP ranges you list
- Workload identity on, so pods can get Azure access without stored keys
- You as cluster admin, and Argo CD installed

Change the name or region in `live/dev/azure/target.hcl`. Change sizes by adding inputs in `live/dev/azure/cluster/terragrunt.hcl` (the names are at the top of `modules/cluster-aks/main.tf`).

## Before you start

1. Do the laptop runbook in the [README](../README.md) once, so the tools and the passphrase are in place.

2. Install the Azure tools: the [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli), then `az aks install-cli`, which adds `kubelogin`.

3. Check your access. You need Owner on the subscription, or Contributor together with User Access Administrator. The second role is needed because one step makes you admin of the new cluster.

4. Sign in and set the subscription.

   ```bash
   az login
   export ARM_SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
   ```

5. Say which IP ranges may reach the Kubernetes API. This line allows only the address you are on now. Separate several ranges with commas.

   ```bash
   export AEGIS_API_ALLOWED_CIDRS="$(curl -s https://checkip.amazonaws.com)/32"
   ```

6. Create the storage for the state file. Do this once. The storage account name must be unique in all of Azure, so pick your own and save it.

   ```bash
   export AEGIS_STATE_RESOURCE_GROUP=aegis-tfstate
   export AEGIS_STATE_STORAGE_ACCOUNT=<3 to 24 lowercase letters and digits>

   az group create -n "$AEGIS_STATE_RESOURCE_GROUP" -l centralindia
   az storage account create -n "$AEGIS_STATE_STORAGE_ACCOUNT" -g "$AEGIS_STATE_RESOURCE_GROUP" \
     -l centralindia --sku Standard_LRS --min-tls-version TLS1_2 --allow-blob-public-access false
   az role assignment create --role "Storage Blob Data Contributor" \
     --assignee "$(az ad signed-in-user show --query id -o tsv)" \
     --scope "$(az storage account show -n "$AEGIS_STATE_STORAGE_ACCOUNT" -g "$AEGIS_STATE_RESOURCE_GROUP" --query id -o tsv)"
   az storage container create -n tfstate --account-name "$AEGIS_STATE_STORAGE_ACCOUNT" --auth-mode login
   ```

   If the last command says you are not authorized, the role has not reached the storage yet. Wait a minute and run it again.

7. Set the passphrase, as in the README: `export TF_VAR_state_passphrase=...`

Every new terminal needs steps 4, 5 and 7 again, plus the two `AEGIS_STATE_` exports from step 6.

## Do it

```bash
make plan  TARGET=dev/azure    # read it: 3 resources for the cluster, 1 for the platform
make apply TARGET=dev/azure    # type yes; about 10 minutes
```

## After

1. Connect.

   ```bash
   make kubeconfig TARGET=dev/azure
   export KUBECONFIG="$PWD/kubeconfig-dev-azure.yaml"
   kubectl get nodes
   ```

   `kubectl` signs in through `kubelogin` with your `az login`. Nothing secret is in the kubeconfig file.

2. Open Argo CD the same way as in the README.

3. Give someone else access: add a role assignment for them on the cluster, with one of the "Azure Kubernetes Service RBAC" roles.

4. Remove it when you are done, or it keeps costing money.

   ```bash
   make destroy TARGET=dev/azure
   ```

   The state storage from step 6 stays. Delete it with `az group delete -n "$AEGIS_STATE_RESOURCE_GROUP"` only when you will not use this target again.

## If something goes wrong

| What you see | Fix |
|---|---|
| `api_allowed_cidrs` ... `is refused` or an empty list | Set `AEGIS_API_ALLOWED_CIDRS` (step 5) |
| `403` or `Unauthorized` in the platform step | The admin role has not reached the cluster yet. Wait a minute, then `make apply TARGET=dev/azure` again |
| `kubelogin: command not found` | `az aks install-cli` |
| `kubectl` hangs or times out | Your IP changed. Set `AEGIS_API_ALLOWED_CIDRS` again and `make apply TARGET=dev/azure` |
| A VM size or zone is not available | Add `node_vm_size = "..."` to the inputs, or change the region in `target.hcl` |
