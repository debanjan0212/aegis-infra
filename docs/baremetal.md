# Runbook: a cluster on your own machines (Talos Linux)

Not run against real machines yet. The module is checked against the real Talos provider and tested with a pretend one. Expect to fix small things on the first real run, and please report them.

Talos Linux is an operating system that does one thing: run Kubernetes. It has no SSH and no shell. You manage each machine through an API, which is why OpenTofu can set up the whole cluster.

## What you get

- A Kubernetes cluster `aegis-dev` on the machines you list
- Talos installed to each machine's disk
- Argo CD installed

## Before you start

1. Do the laptop runbook in the [README](../README.md) once, so the tools and the passphrase are in place.

2. Get the machines ready.
   - 1 or 3 control plane machines, and any number of workers. x86-64, at least 2 CPUs and 4 GB of memory each.
   - Each machine keeps the same IP address: set a static address or a DHCP reservation.
   - Download the bare-metal ISO for Talos 1.14 from https://factory.talos.dev and boot each machine from it. The machine stops in "maintenance mode" and shows its IP address on the screen. Leave it there.

3. Check the network. From the computer you run this on, you must reach port 50000 on every machine and port 6443 on the control plane.

4. Decide the cluster's address.
   - With one control plane machine, use that machine: `https://<its IP>:6443`.
   - With three, put a load balancer or a DNS name in front of them and use that. This module does not create a shared IP for you.

5. Tell the target about your machines. Separate several addresses with commas.

   ```bash
   export AEGIS_BM_ENDPOINT=https://10.0.0.11:6443
   export AEGIS_BM_CONTROLPLANE_IPS=10.0.0.11
   export AEGIS_BM_WORKER_IPS=10.0.0.21,10.0.0.22
   ```

6. Check the disk name. Talos installs to `/dev/sda` unless you say otherwise. For another disk, add a line like `install_disk = "/dev/nvme0n1"` to the inputs in `live/dev/baremetal/cluster/terragrunt.hcl`. Everything on that disk is erased.

7. Set the passphrase, as in the README: `export TF_VAR_state_passphrase=...`

## Do it

```bash
make plan  TARGET=dev/baremetal
make apply TARGET=dev/baremetal    # type yes; about 10 minutes, and each machine restarts once
```

## After

1. Connect.

   ```bash
   make kubeconfig TARGET=dev/baremetal
   export KUBECONFIG="$PWD/kubeconfig-dev-baremetal.yaml"
   kubectl get nodes
   ```

   This kubeconfig holds a client key. Keep the file private.

2. Get the file for `talosctl`, the tool for the machines themselves (logs, restarts, upgrades).

   ```bash
   (cd live/dev/baremetal/cluster && terragrunt output -raw talosconfig) > talosconfig-dev-baremetal
   talosctl --talosconfig talosconfig-dev-baremetal --nodes 10.0.0.11 health
   ```

3. Back up the `.state/` folder together with the passphrase. For this target the state lives on your computer and holds the cluster's root keys. Without it you cannot manage the cluster or issue a new kubeconfig.

4. Open Argo CD the same way as in the README.

5. Remove it.

   ```bash
   make destroy TARGET=dev/baremetal
   ```

   This makes OpenTofu forget the cluster. It does not wipe the machines. Before reusing a machine, wipe it with `talosctl reset`, or boot it from the Talos image again.

## If something goes wrong

| What you see | Fix |
|---|---|
| `Use an odd number of control plane machines` | List 1, 3 or 5 addresses in `AEGIS_BM_CONTROLPLANE_IPS` |
| A timeout while applying the configuration | The machine is not in maintenance mode, or port 50000 is blocked. Check its screen and your firewall |
| The machine does not come back after the restart | The disk name is wrong (step 6), or the machine still boots from the image. Remove the image and boot from disk |
| `kubectl` cannot connect | `AEGIS_BM_ENDPOINT` does not reach the control plane on port 6443 |
