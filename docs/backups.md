# Backups & Data Protection

Because infrastructure and OS state are declarative, no VM image backups are run. Recovery relies on IaC for Compute and app-level backups for state, following a 3-2-1 pattern across local storage, TrueNAS and an offsite NAS.

---

## Data Flow

```mermaid
flowchart LR
    subgraph Sources["Active Workloads"]
        K8s["k3s PVs<br/>(Longhorn)"]
        VMs["Stateful NixOS hosts<br/>(Restic)"]
        HA["Home Assistant"]
        Git["GitLab Repos<br/>(in-cluster)"]
    end

    subgraph Primary["Primary Storage (p-storage-1)"]
        NFS["NFS / SFTP / SMB<br/>/mnt/Storage/backups/*"]
        Data["Live Datasets<br/>applications, documents, media"]
        Snaps["Daily ZFS Snapshots"]
    end

    subgraph Offsite["Offsite & External"]
        NAS2["Offsite NAS (strg-srv02)<br/>ZFS Push via WireGuard"]
        GH["GitHub Mirror<br/>(every push)"]
        OP["1Password<br/>SSH / age Master Keys"]
    end

    K8s -- "NFS" --> NFS
    VMs -- "SFTP (encrypted)" --> NFS
    HA -- "TBD" --> NFS
    NFS --> Snaps
    Data --> Snaps
    Snaps -- "Auto ZFS Push" --> NAS2
    Git -- "SSH Mirror" --> GH
```

---

## Backup Patterns & Retention

For the exact list of backed-up workloads and schedules, check the respective IaC definitions rather than this doc.

| Layer | Mechanism | Destination | Retention / Verification | Source of Truth |
| :--- | :--- | :--- | :--- | :--- |
| **k3s Volumes** | Longhorn recurring jobs | `p-storage-1` NFS (`/mnt/Storage/backups/kube`) | 4h local snapshots (keep 12)<br/>GFS backups: 7d / 4w / 12m (per StorageClass) | [`kubernetes/core/longhorn/recurring-jobs.yml`](../kubernetes/core/longhorn/recurring-jobs.yml) |
| **Stateful NixOS VMs** | Restic via `my.appBackups` module | `p-storage-1` SFTP (`/mnt/Storage/backups/<app>/repo`) | GFS: 7d / 4w / 12m<br/>Automated `--read-data-subset=5%` check | [`nixos/modules/restic-backups/default.nix`](../nixos/modules/restic-backups/default.nix) + per-host `backups.nix` |
| **Home Assistant** | HAOS built-in backups | **TBD** | **TBD** | **TBD** |
| **NAS Datasets** | TrueNAS ZFS snapshots + push replication | Local ZFS → `strg-srv02` over WireGuard | 12m (`applications`, `documents`)<br/>2w (`backups`, `media`) | [`docs/truenas.md`](truenas.md) |
| **Git Repository** | GitLab push mirroring | [`https://github.com/LucaEggenberg/homelab`](https://github.com/LucaEggenberg/homelab) | Every push | GitLab project settings |
| **Encryption Keys** | Manual vault storage | 1Password | Master Ed25519 SSH keys (converted to `age`) | 1Password |

### App-Consistency Patterns (NixOS Restic)

The `my.appBackups` NixOS module supports two consistency strategies depending on the workload:
1. **Cold stop (`stopServices`):** Stops the service before Restic reads state files and guarantees restart via `ExecStopPost` even on failure (used for file/SQLite-backed apps like Jellyfin).
2. **Logical dump (`preBackupScript` / `postBackupScript`):** Dumps databases to plain SQL in a staging directory alongside a `versions.txt` manifest (recording app + DB versions for clean restores), backs up the staging folder, then cleans up the dump (used for PostgreSQL-backed apps like Immich).

---

## Circular Dependencies to Keep in Mind

Two day-to-day conveniences create bootstrap loops during a full bare-metal rebuild:

1. **ArgoCD <-> GitLab:** ArgoCD reconciles from in-cluster `git.eggenberg.io`. During a cold start, point ArgoCD temporarily at the **GitHub mirror** until GitLab's Longhorn volumes are restored.
2. **OpenTofu <-> Garage:** OpenTofu stores its remote state in in-cluster `api.s3.kube.eggenberg.io`. Garage runs on `longhorn-daily-backup`, so either restore the cluster + Garage first or temporarily override the backend if UniFi/Proxmox changes are needed before k3s is online.
3. **k3s <-> `kube-vip`:** All nodes configure `serverAddr = "https://10.10.20.20:6443"`. On a brand-new cluster with no existing etcd, the first node needs `clusterInit = true` temporarily until `kube-vip` brings up the VIP.

See the runbooks for step-by-step procedures:
- [Restoring Kubernetes Volumes](runbooks/restoration/kubernetes-volumes.md)
- [Restoring Restic Snapshots](runbooks/restoration/restic-snapshots.md)
- [Full Cluster Rebuild](runbooks/bootstrap/full-rebuild.md)