# Truenas (`p-storage-1`)

Unlike the rest of the homelab, TrueNAS is configured through the Web UI (ClickOps).
This document acts as the source of truth for its storage layout, permissions, shares, services, and replication topology.

- **Host:** `p-storage-1` (`10.10.10.20` / `storage.eggenberg.io`, inside Private VLAN)
- **Uplink:** dual 10Gbe connection to `USW-Aggregation`
- **System Config Backup:** TODO - automated TrueNAS configuration export is not yet setup.

---

## ZFS Pool & Datasets

A single ZFS pool named `Storage` runs on one 8-wide **RAIDZ2** VDEV (8x 8Tb HDDs)

| Dataset Path | Purpose | Replication |
| :--- | :--- | :--- |
| `/mnt/Storage/applications` | Stateful application data mounted by services | Push to offsite |
| `/mnt/Storage/applications/immich` | Immich photo library (`photos/` bind-mounted by `v-immich-1`) | Push to offsite |
| `/mnt/Storage/backups` | Parent dataset for all automated service backups | Push to offsite |
| `/mnt/Storage/backups/homeassistant` | Home Assistant backups | Push to offsite |
| `/mnt/Storage/backups/immich` | Restic SFTP repository for `v-immich-1` | Push to offsite |
| `/mnt/Storage/backups/jellyfin` | Restic SFTP repository for `v-jellyfin-1` | Push to offsite |
| `/mnt/Storage/backups/kube` | Longhorn NFS backup target for k3s PVCs | Push to offsite |
| `/mnt/Storage/documents` | Personal documents (SMB share) | Push to offsite |
| `/mnt/Storage/media` | Movies, shows, downloads (shared between NFS services and personal SMB) | Push to offsite |
| `/mnt/Storage/strg-srv-02` | Inbound push replication from offsite NAS personal SMB share *(planned rename: `replication/p-storage-2`)* | Inbound from offsite |

---

## Users & Groups

> **Cleanup Note:** Local accounts and groups grew organically and are slated for cleanup (removing legacy `monitor` accounts and standardizing service UIDs).

| Group | Members | Notes |
| :--- | :--- | :--- |
| `admin` | `admin` | TrueNAS administration |
| `user` | `luca` | Personal user |
| `documentuser` | `luca` | Access to `documents` SMB share |
| `media` | `media` | Media service account |
| `mediamaster` | `luca`, `mediaserver`, `k8s-media` | Full media management access |
| `immich` | `immich` | Matches UID/GID `866` on `v-immich-1` |
| `homeassistant` | `luca`, `homeassistant` | Access to `homeassistant` SMB share |
| `restic-backups` | `backup-immich`, `backup-jellyfin` | SFTP-only backup accounts |
| `backup-immich` | `backup-immich` | Primary group for Immich Restic user |
| `backup-jellyfin` | `backup-jellyfin` | Primary group for Jellyfin Restic user |
| `monitor` *(legacy)* | `prometheus`, `k8s-monitoring` | Legacy; pending monitoring stack rebuild |

### Home Directories & SFTP Restrictions

All users have their home directory set to `/var/empty` except:
- `admin`: `/home/admin`
- `backup-immich`: `/mnt/Storage/backups/immich`
- `backup-jellyfin`: `/mnt/Storage/backups/jellyfin`

**Restic SFTP Access:**
Backup users authenticate exclusively via Ed25519 SSH keys (public keys stored in `nixos/secrets/<service>/sftp.pub`, private keys encrypted in `backups.yaml`). Access is currently restricted per user in **Authorized Keys**:

```text
restrict,command="internal-sftp" ssh-ed25519 <public-key> backup-<service>
```

*(Planned: replace per-key restrictions with a global SSH `Match Group restic-backups` block on the next system update.)*

---

## Shares

### SMB Shares

| Share | Dataset | Allowed Access |
| :--- | :--- | :--- |
| `media` | `/mnt/Storage/media` | User: `media`, User: `immich`, Group: `mediamaster` |
| `documents` | `/mnt/Storage/documents` | Group: `documentuser` |

### NFS Exports

| Export Path | Allowed Hosts / Subnets | Consumer(s) |
| :--- | :--- | :--- |
| `/mnt/Storage/backups/kube` | `10.10.20.0/24` | Longhorn backup target (k3s cluster) |
| `/mnt/Storage/media` | `10.10.20.10`, `.11`, `.21`, `.22`, `.23`, `.40`, `.50` | `v-jellyfin-1`, `v-immich-1`, k3s media stack |
| `/mnt/Storage/applications/immich` | `10.10.20.11` | `v-immich-1` photo library |

---

## Data Protection & Offsite Replication

### Local ZFS Snapshots

All snapshot tasks run daily at `00:00` (`0 0 * * *`):

| Dataset | Schedule | Retention |
| :--- | :--- | :--- |
| `Storage/applications` | Daily (`00:00`) | 12 months |
| `Storage/documents` | Daily (`00:00`) | 12 months |
| `Storage/backups` | Daily (`00:00`) | 2 weeks |
| `Storage/media` | Daily (`00:00`) | 2 weeks |

### Offsite Push Replication (`strg-srv02`)

- **Offsite Host:** `strg-srv02` *(planned rename: `p-storage-2`)* — 8× 8 TB RAIDZ2 pool, connected to the home UDM Pro via a Dockerized WireGuard client (`10.10.99.10`).
- **Transport & Firewall:** SSH (TCP `22`) over the WireGuard tunnel, explicitly permitted between `10.10.10.20` and `10.10.99.10` in [`tofu/data/firewall_policies.yml`](../tofu/data/firewall_policies.yml).
- **Replication Tasks:** One **PUSH** replication task per snapshot task above; triggered automatically after snapshot completes.
- **Destination:** `Storage/strg-srv01/<dataset>` *(planned rename: `replication/p-storage-1/<dataset>`)*
- **Reverse Replication:** `strg-srv02` pushes its own personal SMB share back to `/mnt/Storage/strg-srv-02` on `p-storage-1`.

---

## Services

### UPS (NUT Master)

`p-storage-1` connects to the **PowerWalker VI 3000 RLE** UPS via USB and serves status to network clients (such as `p-kube-1,2,3` via `nixos/modules/nutclient/`):

* **UPS Mode:** `Master`
* **Shutdown Timer:** `30` seconds
* **Network Port:** TCP `3493` (allowed from `kube_ips` in UniFi firewall)
* **Monitor User:** `upsmon` (slave credentials stored in `nixos/secrets/nut/password.yaml`)