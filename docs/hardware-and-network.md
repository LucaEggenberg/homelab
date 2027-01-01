# Hardware & Network

This document covers physical hardware within my homelab, Unifi zone assignments and parts of the network that are configured outside OpenTofu. Concrete policies & host/ip configuration can be viewed in [`tofu/data`](../tofu/data).

## Physical Hardware

### Compute & Storage

| Host | Hardware | CPU | Memory | Storage / GPU | Role |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `p-kube-1,2,3` | Custom build | Intel N100 | 1× 16 GB DDR4 | 1 TB NVMe SSD | 3-node HA k3s cluster |
| `p-prmx-1` | HPE ProLiant ML110 Gen10 | Intel Xeon Gold 5120 | 6× 16 GB DDR4 RDIMM | `rpool`: 2× 250 GB SATA SSD (mirror)<br/>`zfs-vm-data`: 4× 500 GB SATA SSD (RAIDZ2)<br/>GPU: NVIDIA RTX A2000 | Proxmox hypervisor (iLO: `10.10.11.222`) |
| `p-storage-1` | Custom build | Intel Core i3-12100 | 128 GB DDR4-3200 | 8× 8 TB HDD (RAIDZ2) | Primary TrueNAS + NUT master |
| `strg-srv02` | Custom build (offsite, future `p-storage-2`) | AMD Ryzen 5 5500 | 64 GB DDR4-3200 | 8× 8 TB HDD (RAIDZ2) | Offsite ZFS replication target |
| `homeassistant` | Raspberry Pi 4 | Broadcom BCM2711 | — | — | Home Assistant OS (HAOS) |

### Networking & Power

* **Router / Firewall:** Ubiquiti UniFi Dream Machine Pro (`UDM Pro`)
* **1GbE Switch:** Ubiquiti UniFi `USW-Pro-24`
* **10GbE Switch:** Ubiquiti UniFi `USW-Aggregation`
* **UPS:** PowerWalker VI 3000 RLE (USB to `p-storage-1`, serving NUT to cluster nodes)

---

## UniFi Zone Mapping

OpenTofu ignores `network_ids` on UniFi firewall zones and networks. VLANs and their zone-membership are maintained manually in UniFi UI and were imported into OpenTofu as a read-only collection for referencing.

| UniFi Zone | Assigned Networks | Notes |
| :--- | :--- | :--- |
| **`Internal`** | `Private`, `Management`, `IOT`\* | Trusted LAN & management |
| **`DMZ`** | `Public` | k3s cluster & public-facing VMs |
| **`Hotspot`** | `Guest` | Isolated guest Wi-Fi |
| **`VPN`** | `wireguard-server` | Default `BLOCK` to all zones except explicit admin & offsite-NAS allow rules |
| **`External`** | `Internet1`, `Internet2` | WAN |
| **`Gateway`** | *(UDM Pro itself)* | Accessible from `Internal` and VPN admin peers |

*\*`IOT` currently sits in `Internal` so proprietary device apps retain local discovery until Home Assistant is ready to replace them. after it is planned for IoT to get its own shut-down zone*

For subnets, VLAN IDs, DHCP ranges, and firewall policies, see [`tofu/data/networks.yml`](../tofu/data/networks.yml) and [`tofu/data/firewall_policies.yml`](../tofu/data/firewall_policies.yml).

---

## DNS & External Access

### Split-Horizon Flow

* **Internal (`Private`, `Public`, `Management`, `VPN`):** Resolved by the UDM Pro (`10.10.10.1`) using records generated from [`tofu/data/hosts.yml`](../tofu/data/hosts.yml).
* **Guest:** Resolved by Pi-hole (`10.10.20.53`), forwarding upstream to Cloudflare.
* **Public (Cloudflare):** Root `A` record points to my static ISP IPv4. WAN TCP `80`/`443` forwards to `traefik-public` (`kube-public`).

### Cloudflare DNS Records

Public DNS is managed manually in [Cloudflare](https://dash.cloudflare.com/).

---

## WireGuard VPN

The WireGuard server runs natively on the UDM Pro (defined in [`tofu/data/vpn.yml`](../tofu/data/vpn.yml)). Access follows a deny-by-default model via UniFi zone rules:
* **Admin peers** (`wg_admin_ips`) can reach the UDM Gateway, `Internal`, and `DMZ`.
* **Offsite NAS** (`wg_offsite_nas_ip`) is locked down strictly to bidirectional SSH (`TCP 22`) with `p-storage-1` for ZFS replication.