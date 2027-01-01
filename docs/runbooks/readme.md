# Runbooks

Step-by-step operational procedure grouped by intent.

## Workflows (Day-to-Day business)

| Runbook | When to Use |
| :--- | :--- |
| [Secrets Management](workflows/secrets.md) | Creating secrets, converting SSH keys to `age`, adding/rotating recipients |
| [NixOS Operations](workflows/nixos.md) | Rebuilding hosts, updating flake inputs, onboarding new hosts |
| [Adding a Service](workflows/add-service.md) | Deploying a new Kubernetes app (or external route) with TLS and internal/public DNS |
| [Adding a VM](workflows/add-vm.md) | Provisioning a new Proxmox VM with OpenTofu, NixOS, SOPS, and optional Restic backups |

## Restoration

| Runbook | When to Use |
| :--- | :--- |
| [Kubernetes Volumes](restoration/kubernetes-volumes.md) | Rolling back or recovering a Longhorn PVC from TrueNAS NFS backups |
| [Restic Snapshots](restoration/restic-snapshots.md) | Restoring file-backed or PostgreSQL-backed NixOS VMs from TrueNAS SFTP repositories |

## Bootstrap

| Runbook | When to Use |
| :--- | :--- |
| [TrueNAS & Proxmox](bootstrap/truenas-and-proxmox.md) | Replacing a failed disk or rebuilding ClickOps configuration on `p-storage-1` / `p-prmx-1` |
| [Full Cluster Rebuild](bootstrap/full-rebuild.md) | Cold-start rebuild sequence that breaks the GitLab, Garage, and `kube-vip` bootstrap loops |