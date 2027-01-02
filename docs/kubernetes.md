# Kubernetes

The cluster runs **3-node HA k3s** on `p-kube-1`, `p-kube-2` and `p-kube-3` (embedded etcd, control-plane + workloads on all three nodes). Built-in `servicelb` and `traefik` are disabled in favor of explicitly managed GitOps components.

---

## GitOps & App-of-Apps

Cluster state is continuously reconciled by ArgoCD using the App-of-Apps pattern:
- [`kubernetes/applicationset.yml`](../kubernetes/applicationset.yml) defines the `homelab` `ApplicationSet`, which watches [`https://git.eggenberg.io/luca/homelab.git`](https://git.eggenberg.io/luca/homelab.git) (`HEAD`).
- Any `app.yml` matching `kubernetes/*/*/app.yml` is automatically picked up and deployed into the cluster.
- Most applications enable `syncPolicy.automated`. **Exception:** `kubernetes/core/argocd/` intentionally omits automated sync, so ArgoCD upgrades stay manual.

## Core Infrastructure (`kubernetes/core/`)

Here lie core components of the kubernetes cluster.

### Networking & Ingress

- **`kube-vip` (`v0.9.0`, `kube-system`):** Runs as a DaemonSet on `enp1s0` with ARP leader election, providing both the Kubernetes API VIP (`10.10.20.20:6443`) and `Service` `LoadBalancer` IPs.
- **Dual Traefik (`35.2.0`, `traefik`):** Traffic is split between two independent Traefik instances selected via `kubernetes.io/ingress.class`:
  - **`traefik-public` (`10.10.20.40`):** Receives port-forwarded WAN traffic (`80` → `443` redirect). Only services intended for internet access attach here.
  - **`traefik-internal` (`10.10.20.50`):** Internal-only LAN/VPN access (`80` → `443` redirect) plus TCP `ssh` entrypoint on port `2222` (routed to `gitlab-gitlab-shell`).
- **`cert-manager` (`v1.17.2`, `cert-manager`):** Provisions Let's Encrypt production certificates via `cloudflare-clusterissuer` using **DNS-01 validation** (allowing valid TLS certificates for internal-only `*.kube.eggenberg.io` hostnames without exposing them to the internet).

### Secrets

- **`sops-secrets-operator` (`0.30.2`, `sops`):** Watches `SopsSecret` CRDs (`*.sops.yml`) across namespaces and materializes standard Kubernetes `Secret` objects.
- Decryption uses the `s-sops-operator` age private key mounted from the manually bootstrapped `sops-age-key` Kubernetes Secret (`/etc/sops-age/keys.txt`).

### Storage

- **`longhorn` (`v1.8.1`, `longhorn-system`):** Distributed block storage with 3 replicas across the cluster (`ext4`, `storageReservedPercentageForDefaultDisk: 7.5`).
  - **UI:** `https://longhorn.kube.eggenberg.io` (`traefik-internal`)
  - **Backup Target:** `nfs://p-storage-1.eggenberg.io:/mnt/Storage/backups/kube`
  - **StorageClasses:**
    - `longhorn-weekly-backup`
    - `longhorn-daily-backup` *(cluster default)*
  - **Recurring Jobs (`recurring-jobs.yml`):**
    | Job | Schedule (UTC) | Task | Retention | Applies To |
    | :--- | :--- | :--- | :--- | :--- |
    | `volume-four-hour-snapshot` | Every 4h (`0 */4 * * *`) | Snapshot | 12 | `longhorn-snapshots`, `default` |
    | `volume-daily-backup` | Daily `03:00` | Backup | 7 | `longhorn-daily-backup`, `default` |
    | `volume-weekly-backup` | Sun `02:00` | Backup | 4 | `longhorn-daily-backup`, `longhorn-weekly-backup`, `default` |
    | `volume-monthly-backup` | 1st `01:00` | Backup | 12 | `longhorn-daily-backup`, `longhorn-weekly-backup`, `default` |
- **`csi-driver-smb` (`1.20.0`, `kube-system`):** Provides the `monitoring-smb` StorageClass (`//storage.eggenberg.io/monitoring`, currently legacy/unused pending monitoring rebuild; `smb-sc.yml` is an unused upstream placeholder).

## Applications (`kubernetes/apps/`)

Here lie all User-facing apps. These need no introduction; for explicit details, manifests, charts, and value-files look inside [`kubernetes/apps/`](../kubernetes/apps/).