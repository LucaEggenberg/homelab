# TrueNAS & Proxmox Setup / Recovery

As `p-storage-1` (TrueNAS) and `p-prmx-1` (Proxmox) are configured via Web-UI rather than IaC, this runbook captures their recovery and rebuild checklists.

---

## 1. TrueNAS (`p-storage-1`)

Refer to [`docs/truenas.md`](../../truenas.md) for the full dataset, user/group, share, and snapshot tables.

### Scenario A: Replacing a Failed RAIDZ2 Disk

The `Storage` pool uses 8-wide **RAIDZ2** (tolerates up to 2 simultaneous drive failures):
1. Identify the faulted disk serial number under **Storage -> Disks** (or `zpool status Storage`).
2. Offline the failed disk in the UI (**Storage -> Manage Devices -> Offline**), physically swap the drive with a matching >=8TB HDD.
3. In **Storage -> Manage Devices**, select the faulted member -> **Replace** pick the new disk.
4. Monitor resilver progress until `zpool status Storage` reports `ONLINE` with zero errors.

### Scenario B: Rebuilding TrueNAS OS (Pool Intact)

1. Install TrueNAS on the boot drive and assign static IP `10.10.10.20` (Private VLAN, hostname `p-storage-1`) or let UniFi DHCP assign it via MAC `a0:36:9f:bf:18:64`.
2. **Import the existing pool:** **Storage -> Import Pool** -> select `Storage`.
3. Recreate configuration from [`docs/truenas.md`](../../truenas.md):
   * Users, groups, home directories, and SFTP Authorized Keys (`nixos/secrets/*/sftp.pub`)
   * SMB shares (`media`, `documents`, `homeassistant`) and NFS exports (`backups/kube`, `media`, `applications/immich`)
   * UPS service (`PowerWalker VI 3000 RLE`, Mode: `Master`, Shutdown timer: `30s`, user `upsmon` matching `nixos/secrets/nut/password.yaml`)
   * Snapshot tasks (`0 0 * * *`) and push replication tasks to `strg-srv02` (`10.10.99.10`)
4. **Update pinned SSH host key:** Reinstalling TrueNAS regenerates its SSH host key. Fetch the new `ssh-ed25519` key (`ssh-keyscan -t ed25519 10.10.10.20`) and update `nasHostPublicKey` in [`nixos/modules/restic-backups/default.nix`](../../../nixos/modules/restic-backups/default.nix), then rebuild the stateful NixOS VMs.

### Scenario C: Total Pool Loss (Restore from Offsite `strg-srv02`)

1. Rebuild TrueNAS OS and create a fresh 8×8 TB RAIDZ2 pool named `Storage`.
2. Ensure WireGuard tunnel on `strg-srv02` (`10.10.99.10`) is up and UniFi firewall rules allow SSH (`TCP 22`) between `10.10.10.20` and `10.10.99.10`.
3. Create a one-time **PULL** replication task on `p-storage-1` from `strg-srv02`'s `Storage/strg-srv01/<dataset>` back into `Storage/<dataset>` for `applications`, `backups`, `documents`, and `media`.
4. Once replication finishes, reconfigure shares, users, NUT, and outgoing daily snapshots/push replication per Scenario B.

---

## 2. Proxmox (`p-prmx-1`)

### Base Host Installation

1. Install Proxmox VE on `rpool` (2× 250 GB SATA SSD mirror), hostname `p-prmx-1.eggenberg.io`, IP `10.10.10.5/24` (Private VLAN, gateway `10.10.10.1`, DNS `10.10.10.1`).
2. Create ZFS pool `zfs-vm-data` on the 4× 500 GB SATA SSDs in **RAIDZ2** and register it as Proxmox VM disk storage.
3. Configure **VLAN-aware `vmbr0`** so OpenTofu can tag VMs onto VLAN 2 (`Public`), etc.

### TLS Certificate (ACME + Cloudflare DNS-01)

1. Under **Datacenter -> ACME**, add a Let's Encrypt account and a Cloudflare DNS plugin challenge using your Cloudflare API token.
2. Under **p-prmx-1 -> System -> Certificates**, add domain `p-prmx-1.eggenberg.io` using the Cloudflare plugin and click **Order Certificates Now** (OpenTofu enforces `pm_tls_insecure = false`).

### OpenTofu API Token

Create user/token `tofu@pam!tofu-token` with VM provisioning permissions and update `PM_API_TOKEN_SECRET` in `tofu/secrets.sops.env` (via `sops`) if regenerated.

### PCI Passthrough & Resource Mappings (RTX A2000)

1. Enable IOMMU in `/etc/kernel/cmdline` (or GRUB) (`intel_iommu=on iommu=pt`), load `vfio`, `vfio_iommu_type1`, `vfio_pci`, and blacklist `nouveau`/`nvidia` on the Proxmox host, then reboot.
2. Verify the RTX A2000 video and audio devices (IOMMU Group 1) via `lspci -nn | grep -i nvidia`.
3. Under **Datacenter -> Resource Mappings -> PCI Devices**, create the two exact mapping IDs referenced by `tofu/data/hosts.yml`:
   * `jellyfin_gpu` -> RTX A2000 VGA controller
   * `jellyfin_gpu_audio` -> RTX A2000 HDMI/DP audio controller

### VM Templates

Recreate the base Cloud-Init templates expected by `tofu/variables.tf` (`nixos-template` and `debian-cloud-template`) on `zfs-vm-data` before running `tofu apply` to recreate VMs.