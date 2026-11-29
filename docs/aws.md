# Runbook: a cluster on AWS (EKS)

Not run against a real account yet. The module is checked against the real AWS provider and tested with a pretend one. Expect to fix small things on the first real run, and please report them.

It costs money from the minute the cluster exists until you destroy it. The NAT gateway and the EKS control plane are billed by the hour even with nothing running on them.

## What you get

- A network `aegis-dev` in `ap-south-1`: two public and two private subnets across two zones, and one NAT gateway
- EKS cluster `aegis-dev` with a group of 2 to 4 `t3.large` nodes in the private subnets
- The Kubernetes API reachable only from the IP ranges you list
- Kubernetes Secrets encrypted with a key of their own that rotates every year
- Control plane logs sent to CloudWatch
- You as cluster admin, and Argo CD installed

Change the name or region in `live/dev/aws/target.hcl`. Change sizes by adding inputs in `live/dev/aws/cluster/terragrunt.hcl` (the names are at the top of `modules/cluster-eks/main.tf`).

The group stays at 2 nodes until an autoscaler is installed in the cluster. That comes from `aegis-deploy`.

## Before you start

1. Do the laptop runbook in the [README](../README.md) once, so the tools and the passphrase are in place.

2. Install the [AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html), version 2.

3. Check your access. The first run creates a network, IAM roles, a KMS key and the cluster, so use an administrator role.

4. Sign in and confirm which account you are in.

   ```bash
   export AWS_PROFILE=<your profile>
   aws sso login            # skip this if your profile uses access keys
   aws sts get-caller-identity
   ```

5. Say which IP ranges may reach the Kubernetes API. This line allows only the address you are on now. Separate several ranges with commas.

   ```bash
   export AEGIS_API_ALLOWED_CIDRS="$(curl -s https://checkip.amazonaws.com)/32"
   ```

6. Choose a name for the bucket that keeps the state file. It must be unique in all of AWS. Save the name.

   ```bash
   export AEGIS_STATE_BUCKET=<your unique bucket name>
   ```

7. Set the passphrase, as in the README: `export TF_VAR_state_passphrase=...`

Every new terminal needs the exports from steps 4 to 7 again.

## Do it

```bash
make plan TARGET=dev/aws                              # read it: 23 resources for the cluster, 1 for the platform
TG_BACKEND_BOOTSTRAP=true make apply TARGET=dev/aws   # type yes; about 20 minutes
```

`TG_BACKEND_BOOTSTRAP=true` lets Terragrunt create the state bucket. It is needed on the first run only. If `make plan` complains that the bucket does not exist, add it to that command too.

## After

1. Connect.

   ```bash
   make kubeconfig TARGET=dev/aws
   export KUBECONFIG="$PWD/kubeconfig-dev-aws.yaml"
   kubectl get nodes
   ```

   `kubectl` signs in by running `aws eks get-token` with your profile. Nothing secret is in the kubeconfig file.

2. Open Argo CD the same way as in the README.

3. Give someone else access: add an EKS access entry for their IAM role in the console, under the cluster's Access tab.

4. Remove it when you are done, or it keeps costing money.

   ```bash
   make destroy TARGET=dev/aws
   ```

   The KMS key shows as "pending deletion" for seven days. That is normal. The state bucket stays. Empty and delete it in the console only when you will not use this target again.

## If something goes wrong

| What you see | Fix |
|---|---|
| `api_allowed_cidrs` ... `is refused` or an empty list | Set `AEGIS_API_ALLOWED_CIDRS` (step 5) |
| `ExpiredToken` or `Unable to locate credentials` | `aws sso login`, and check `AWS_PROFILE` |
| `bucket does not exist` | Add `TG_BACKEND_BOOTSTRAP=true` in front of the command |
| `Unauthorized` from `kubectl` | You are signed in as a different role than the one that created the cluster. Switch back, or add an access entry |
| `kubectl` hangs or times out | Your IP changed. Set `AEGIS_API_ALLOWED_CIDRS` again and `make apply TARGET=dev/aws` |
| Destroy stops on the network | A load balancer made from inside the cluster is still there. Delete the Kubernetes Service or Ingress that made it, then destroy again |
