# NixOS

All linux servers (both bare-metal k3s nodes and Proxmox VMs) are configured declaratively through a single monolithic flake at [`nixos/flake.nix`](../nixos/flake.nix).

## Host Inventory

| Host | Type | Profile Modules | Primary Workload | Backups |
| :--- | :--- | :--- | :--- | :--- |
| `p-kube-1` | Physical | `kubernetes`, `nutclient`, `physical` | k3s HA server node 1 | Longhorn → TrueNAS NFS |
| `p-kube-2` | Physical | `kubernetes`, `nutclient`, `physical` | k3s HA server node 2 | Longhorn → TrueNAS NFS |
| `p-kube-3` | Physical | `kubernetes`, `nutclient`, `physical` | k3s HA server node 3 | Longhorn → TrueNAS NFS |
| `v-gitlab-runner-1` | Proxmox VM | `proxmox-vm` | GitLab CI Docker/Nix runner | Stateless (IaC only) |
| `v-jellyfin-1` | Proxmox VM | `proxmox-vm`, `restic-backups` | Jellyfin + RTX A2000 transcoding | Restic SFTP -> NAS |
| `v-immich-1` | Proxmox VM | `proxmox-vm`, `restic-backups` | Immich + PostgreSQL + Redis + ML | Restic SFTP -> NAS |

## Module Architecture

Each host automatically inherits `baseModules` in `flake.nix`, then composes role-specific modules from `nixos/modules`.

### Base Modules

| Module | What It Configures |
| :--- | :--- |
| `users/luca` | Primary admin user (`wheel`, `networkmanager`, SSH public key) |
| `users/gitlab` | Service user (`wheel`, SSH key, passwordless sudo limited to `switch-to-configuration` for future CI/CD rebuilds) |
| `modules/system` | `systemd-boot` (EFI at `/boot`), `stateVersion = "25.05"`, flakes enabled, store auto-optimisation, weekly GC (`--delete-older-than 7d`), passwordless `wheel` sudo, base tools (`git`, `neovim`, `curl`) |
| `modules/common` | Bash aliases (`vi`/`vim` → `nvim`, `mkdir -pv`), locale (`en_US.UTF-8`, `Etc/UTC`, `sg` keymap), `sops.age.keyFile = "/var/lib/sops/keys.txt"` |
| `modules/server` | OpenSSH on port `22` (key-only, no password auth, no root login), firewall TCP `80`/`443`, `prometheus-node-exporter` (WIP) |

### Role Modules

* **`modules/physical`:** Enables `NetworkManager` and NixOS firewall.
* **`modules/proxmox-vm`:** Enables `cloud-init` (`NoCloud`, `ConfigDrive`), `systemd-networkd` (static IP via Cloud-Init, DHCP disabled), `qemuGuest`, virtio/ISO kernel modules, and label-based disk mounts (`nixos`, `ESP`).
* **`modules/kubernetes`:** Runs k3s in `server` mode joining the cluster. installs all necessary tools for `longhorn` and `nfs` shares.
* **`modules/nutclient`:** Runs NUT in `netclient` mode monitoring `ups@storage.eggenberg.io` as `slave` (`upsmon`, password from `nixos/secrets/nut/password.yaml`).
* **`modules/restic-backups`:** Custom `my.appBackups` module (detailed below).

## Secrets

All NixOS hosts read their decryption keys from `/var/lib/sops/keys.txt`. Rather than generating a unique key per machine, secrets are grouped by service or group domain in [`.sops.yaml`](../.sops.yaml):

| Secret Path | Group / Service Recipient | Consumed By |
| :--- | :--- | :--- |
| `nixos/secrets/kubernetes/` | `g-kubernetes-nodes` | `p-kube-1,2,3` |
| `nixos/secrets/nut/` | `g-nut-clients` | `p-kube-1,2,3` |
| `nixos/secrets/gitlab/` | `s-gitlab-runner` | `v-gitlab-runner-1` |
| `nixos/secrets/immich/` | `s-immich` | `v-immich-1` |
| `nixos/secrets/jellyfin/` | `s-jellyfin` | `v-jellyfin-1` |

This lets new nodes join an existing group (e.g., adding `p-kube-4`) by simply deploying the domain key, no re-encryption of existing secrets required. See [Secrets Management](runbooks/workflows/secrets.md) for the full key workflow.

## Automated App Backups

`nixos/modules/restic-backups/default.nix` standardizes Restic backups across stateful machines.
- **Transpor:** SFTP over SSH to `p-storage-1` with TrueNAS's `ssh-ed25519` host key pinned system-wide (`StrictHostKeyChecking=yes`)
- **Repository Path:** `sftp:backup-<job>@10.10.10.20:/mnt/Storage/backups/<job>/repo`
- **Consistency Hooks:**
  - `stopServices`: Stops systemd units before backup and restarts them uncondiionally in `backupCleanupCommand` even if the backup fails.
  - `preBackupScript` / `postBackupScript`: Used by `v-immich-1` to record `versions.txt` and run a cllean plain-SQL `pg_dump` (maximizing Restic deduplication) before removing the temporary dump
- **Retention & Verification:** `--keep-daily 7 --keep-weekly 4 --keep-monthly 12`, plus `--read-data-subset=5%` repository checks and a 10-minute randomized timer delay (`Persistent = true`)