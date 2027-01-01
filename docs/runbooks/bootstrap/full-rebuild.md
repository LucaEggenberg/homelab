# Full Cluster & Homelab Rebuild

Because ArgoCD reconciles from in-cluster GitLab (`git.eggenberg.io`), OpenTofu stores remote state in an in-cluster S3 backend (`api.s3.kube.eggenberg.io`), and k3s nodes join via `kube-vip` (`10.10.20.20`), a bare-metal rebuild must follow a specific order to break those circular dependencies.

## Phase 1: Edge Network

1. Restore the UDM Pro from a UniFi cloud/local backup (or recreate the base VLANs and zones from [`docs/hardware-and-network.md`](../../hardware-and-network.md))
2. Verify internal DNS (`10.10.10.1`) is reachable and static DHCP leases put `p-storage-1` (`10.10.10.20`), `p-prmx-1` (`10.10.10.5`), and `p-kube-1,2,3` (`10.10.20.21,22,23`) on their expected IPs.
3. Clone this repository locally from the **GitHub mirror:**
   ```sh
   git clone https://github.com/LucaEggenberg/homelab.git
   cd homelab
   ```
4. Export your `u-luca` age key from 1Password, so `sops` works locally.

---

## Phase 2: Storage & Hypervisor

Follow [TrueNAS & Proxmox Setup / Recovery](./truenas-and-proxmox.md) to bring up:
- `p-storage-1` with `/mnt/Storage/backups/kube`, `/mnt/Storage/backups/{immich,jellyfin}`, `/mnt/Storage/media` and `/mnt/Storage/applications/immich` accessible.
- `p-prmx-1` with `zfs-vm-data`, ACME TLS, `tofu@pam!tofu-token`, RTX A2000 PCI mappings, and VM templates.

---

## Phase 3: Bootstrap the k3s HA Cluster

1. Install minimal NixOS on `p-kube-1`, `p-kube-2` and `p-kube-3` and copy newly generated `/etc/nixos/hardware-configuration.nix` to `nixos/hosts/p-kube-*/hardware-configuration.nix`
2. Deploy the `g-kubernetes-nodes` and `g-nut-clients` age keys to `/var/lib/sops/keys.txt` on all three nodes (see [Secrets Management](../workflows/secrets.md)).
3. **Break the `kube-vip` cold-start loop on `p-kube-1`:**
   All nodes normally join `serverAddr = "https://10.10.20.20:6443"`, which does not exist until `kube-vip` runs. Temporarily edit `nixos/modules/kubernetes/k3s.nix` (or override in `hosts/p-kube-1/default.nix`) so `p-kube-1` boots with `clusterInit = true` and without `serverAddr`.
4. Rebuild `p-kube-1` so etcd initializes and k3s starts on `10.10.20.21:6443`.
5. Grab `/etc/rancher/k3s/k3s.yaml` from `p-kube-1`, point `server:` temporarily at `https://10.10.20.21:6443`, and apply `kube-vip`:
   ```sh
   kubectl apply -f kubernetes/core/kube-vip/rbac.yml
   kubectl apply -f kubernetes/core/kube-vip/daemonset.yml
   ```
6. Verify the VIP `10.10.20.20:6443` answers, then revert the temporary `clusterInit` override on `p-kube-1`, rebuild `p-kube-1`, and rebuild `p-kube-2` and `p-kube-3` so they join `https://10.10.20.20:6443`.
7. Confirm all three nodes are `Ready`:
   ```sh
   kubectl get nodes
   ```

---

## Phase 4: Cluster Secrets & ArgoCD

1. **Create the `sops-age-key` secret manually** (export SSH-key from 1Password):
   ```sh
   nix-shell -p ssh-to-age --run 'ssh-to-age -private-key -i /path/to/key > /tmp/s-sops-operator.txt'
   kubectl create namespace sops
   kubectl -n sops create secret generic sops-age-key --from-file=keys.txt=/tmp/s-sops-operator.txt
   rm -f /tmp/s-sops-operator.txt
   ```
2. **Install ArgoCD via Helm** matching `kubernetes/core/argocd`:
   ```sh
   helm repo add argo https://argoproj.github.io/argo-helm
   helm install argocd argo/argo-cd \
     --namespace argocd --create-namespace \
     --values kubernetes/core/argocd/helm-values.yml
   ```
3. **Bootstrap the `ApplicationSet` temporarily from Github:**
   Apply a temporary copy of `kubernetes/applicationset.yml` (and core `app.yml` sources if GitLab is unreachable) pointed at `https://github.com/LucaEggenberg/homelab.git` so ArgoCD deploys `sops-secrets-operator`, `cert-manager`, `traefik-internal`, `traefik-public`, and `longhorn`.
4. Wait until `longhorn` is healthy and connected to `nfs://p-storage-1.eggenberg.io:/mnt/Storage/backups/kube`.

---

## Phase 5: Restore Core Stateful Volumes

1. Use [Restoring Kubernetes Volumes](../restoration/kubernetes-volumes.md) to restore Longhorn PVCs from TrueNAS backups in priority order:
   1. **`garage-system` (`garage`):** Restores the `tofu-state` S3 bucket.
   2. **`gitlab`:** Restores Git repositories, databases, and registry.
   3. **Remaining stateful apps** (`authentik`, `pihole`, `media`).
2. Verify [`https://git.eggenberg.io`](https://git.eggenberg.io) and [`https://api.s3.kube.eggenberg.io`](https://api.s3.kube.eggenberg.io) are reachable.

---

## Phase 6: Close the GitOps & OpenTofu Loops

1. Re-apply the unmodified [`kubernetes/applicationset.yml`](../../../kubernetes/applicationset.yml) so ArgoCD switches back to `https://git.eggenberg.io/luca/homelab.git`.
2. Verify OpenTofu connects to the restored Garage S3 state:
   ```sh
   cd tofu
   direnv allow
   tofu init
   tofu plan
   ```

---

## Phase 7: Rebuild Proxmox VMs & Restore Restic State

1. Run `tofu apply` to recreate any missing Proxmox VMs (`v-gitlab-runner-1`, `v-jellyfin-1`, `v-immich-1`) and verify UniFi firewall/DNS/WireGuard policies.
2. Deploy each VM's `age` service key to `/var/lib/sops/keys.txt`.
3. Rebuild each VM from `nixos/flake.nix` (see [NixOS Operations](../workflows/nixos.md)).
4. Restore stateful VM data (`v-jellyfin-1`, `v-immich-1`) via [Restoring Restic Snapshots](../restoration/restic-snapshots.md).
5. **TBD: Home Assistant**