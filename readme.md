[![NixOS](https://img.shields.io/badge/NixOS-0F2733?style=plastic&logo=nixos&logoColor=5277C3)](https://nixos.org/)
[![OpenTofu](https://img.shields.io/badge/OpenTofu-0F2733?style=plastic&logo=opentofu&logoColor=F0CD13)](https://opentofu.org/docs/)
[![Kubernetes](https://img.shields.io/badge/Kubernetes-326CE5?style=plastic&logo=kubernetes&logoColor=white)](https://kubernetes.io/docs/home/)
[![ArgoCD](https://img.shields.io/badge/ArgoCD-0F2733?style=plastic&logo=argo&logoColor=EF7B4D)](https://argo-cd.readthedocs.io/en/stable/)

# Homelab

Documenting my homelab journey and moving towards a single source of truth.

This repository is built around a declarative and GitOps-driven stack, the primary repo lives on my self-hosted GitLab instance at [git.eggenberg.io](https://git.eggenberg.io/) and mirrors automatically to GitHub on every push for redundancy (or disaster).

## Documentation

### Core Stack

* **OS Configuration (`./nixos`):** A single monolithic NixOS flake managing all physical and virtual hosts declaratively.
* **Infrastructure Provisioning (`./tofu`):** OpenTofu translating high-level Yaml files into Unifi network/firewall/DNS/VPN configs and Proxmox VMs, backed by S3 remote state in Garage.
* **Container Orchestration (`./kubernetes`):** 3-node HA k3s cluster managed via ArgoCD (App-of-Apps pattern), `kube-vip`, dual Traefik instances, `cert-manager` and Longhorn distributed storage.
* **Secrets (`.sops.yaml`):** SOPS + `age` encryption across NixOS (`sops-nix`), Kubernetes (`sops-secrets-operator`) and OpenTofu (`direnv`). Private-Keys are are generated as ED25519 keys in Password-Manager and converted to `age`.
* **Storage:** TrueNAS (`p-storage-1`) for ZFS storage, NFS/SMB/SFTP, NUT UPS master, and offsite replication.
* **Virtualization:** Proxmox (`p-prmx-1`) for heavy compute and GPU passthrough VMs.

### Reference Docs

| Document | Covers |
| :--- | :--- |
| [Hardware & Network](docs/hardware-and-network.md) | Physical hardware, VLANs, UniFi zones, IP allocation, DNS/Cloudflare, WireGuard |
| [Provisioning (OpenTofu)](docs/provisioning.md) | Yaml data abstraction, Garage S3 state, `direnv`, firewall ordering logic, `ignore_changes` caveats |
| [NixOS](docs/nixos.md) | Monolithic flake, host matrix, shared & role modules, `sops-nix`, custom Restic backup module |
| [Kubernetes](docs/kubernetes.md) | HA k3s, `kube-vip`, ArgoCD App-of-Apps, dual Traefik, cert-manager, Longhorn, deployed apps |
| [TrueNAS](docs/truenas.md) | ClickOps documentation: ZFS pool, datasets, users/groups, SMB/NFS/SFTP shares, NUT, snapshots & replication |
| [Backups](docs/backups.md) | 3-2-1 strategy, retention matrix across Longhorn/Restic/ZFS, offsite push, circular dependencies |
| [Home Assistant](docs/homeassistant.md) | RPi4 HAOS setup, external ingress, placeholder dashboards, planned IoT network isolation |

### Runbooks

Browse the full [Runbook Index](docs/runbooks/readme.md) or jump directly to a procedure:

* **Workflows:** [Secrets Management](docs/runbooks/workflows/secrets.md) - [NixOS Operations](docs/runbooks/workflows/nixos.md) - [Adding a Service](docs/runbooks/workflows/add-service.md) - [Adding a VM](docs/runbooks/workflows/add-vm.md)
* **Restoration:** [Kubernetes Volumes (Longhorn)](docs/runbooks/restoration/kubernetes-volumes.md) - [Restic Snapshots (Immich & Jellyfin)](docs/runbooks/restoration/restic-snapshots.md)
* **Bootstrap:** [TrueNAS & Proxmox Setup](docs/runbooks/bootstrap/truenas-and-proxmox.md) - [Full Cluster Rebuild](docs/runbooks/bootstrap/full-rebuild.md)

---

## Quick Start

Clone the repository:
```sh
git clone ssh://git@git.eggenberg.io:2222/luca/homelab.git
cd homelab
```

Make your life easier setting up cannonical hostnames:
```sh
vi ~/.ssh/config
```
```
Host *
  CanonicalizeHostname yes
  CanonicalDomains eggenberg.io
  CanonicalizeMaxDots 0
```

### OpenTofu

Requires `direnv` and `sops` (with your `u-luca` age key available via `SOPS_AGE_KEY_FILE`):

```sh
cd tofu
direnv allow
tofu init
tofu plan
tofu apply
```

### NixOS

From a NixOS workstation:

```sh
cd nixos
nixos-rebuild switch --flake .#<host> --target-host luca@<host> --use-remote-sudo
```

From macOS (delegating the build to the target `x86_64-linux` host):

```sh
cd nixos
nix run nixpkgs#nixos-rebuild -- switch \
  --flake .#<host> \
  --target-host luca@<host> \
  --build-host luca@<host> \
  --use-remote-sudo
```

### Secrets (SOPS)

```sh
# Encrypt a secret
sops -e -i kubernetes/apps/pihole/pihole-secrets.sops.yml

# Edit an existing encrypted secret in-place
sops kubernetes/apps/pihole/pihole-secrets.sops.yml

# Re-encrypt files after changing recipients in .sops.yaml
sops updatekeys <file>
```

## Roadmap & Known Tech Debt

Items intentionally deferred so documentation reflects the current state accurately:

- **CI/CD Pipelines:**
  - [ ] Rewrite `.gitlab-ci.yml` and `.gitlab/ci/` (currently legacy/broken; references old `infrastructure/` and `pipelines/gitlab/` paths)
  - [ ] Remove or migrate legacy GitLab secrets (`minio-secrets`, `registry-storage-secret`)
- **TrueNAS:**
  - [ ] Automate TrueNAS system configuration backups
  - [ ] Clean up users/groups and remove legacy `monitor` group
  - [ ] Migrate Restic SFTP users from per-key `Authorized Keys` restrictions to SSH `Match Group restic-backups`
  - [ ] Rename replication datasets (`strg-srv-02` / `strg-srv01` → `replication/p-storage-2` / `replication/p-storage-1`) and rename offsite host to `p-storage-2`
- **Kubernetes:**
  - [ ] Rebuild `homepage` dashboard (currently broken and lists stale apps)
  - [ ] Complete `authentik` SSO setup and wire up the `authentik-auth` Traefik middleware
  - [ ] Remove unused placeholder `kubernetes/core/csi/smb-sc.yml`
  - [ ] Clean up media stack naming/config drift (`huntarr` vs `houndarr`, `flaresolverr` vs `byparr`, `gluetun` `TZ: UTC/UTC`, `houndarr` UID/GID vs `fsGroup`)
  - [ ] Rebuild monitoring & alerting stack (Prometheus/Grafana/node-exporter)
- **NixOS & Proxmox:**
  - [ ] Parameterize `services.openiscsi.name` in `nixos/modules/kubernetes/longhorn.nix` per host (`${config.networking.hostName}`)
  - [ ] Audit Immich local directories (`upload/`, `profile/`, `backups/`) vs. Restic backup scope
  - [ ] Align Jellyfin `tmpfs` mount (`/var/cache/jellyfin/transcodes`) with Restic exclude paths (`/var/lib/jellyfin/transcodes`)
  - [ ] Narrow default firewall ports `80`/`443` in `nixos/modules/server/networking.nix`
  - [ ] Document/automate Proxmox VM template creation (`nixos-template`, `debian-cloud-template`)
- **Networking & Home Assistant:**
  - [ ] Replace placeholder Home Assistant dashboards under `configs/homeassistant/`
  - [ ] Move `IOT` VLAN out of the `Internal` UniFi zone once Home Assistant is fully usable
  - [ ] Revisit Pi-hole scope (currently assigned to `Guest` VLAN only)
  - [ ] Revisit `meta.role` tags in `tofu/data/hosts.yml` for `p-kube-1,2,3`