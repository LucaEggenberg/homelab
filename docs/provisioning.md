# Provisioning (OpenTofu)

OpenTofu (`./tofu/`) manages both UniFi (networks, DNS, static DHCP leases, firewall groups & policies, port forwards, and wireguard VPN) and Proxmox (VM lifecycle).

Instead of writing raw HCL blocks per host or firewall rule, all resource definitions are abstracted into YAML files under [`tofu/data`](../tofu/data/). [`tofu/main.tf`](../tofu/main.tf) translates those yaml structures into reusable local modules, defined in [`tofu/modules`](../tofu/modules/).

## State & Secrets

### Remote State (Garage S3)

Tofu State is stored in a self-hosted Garage S3 instance (connection details in [`tofu/backend.tf`](../tofu/backend.tf)).
- Endpoint: `https://api.s3.kube.eggenberg.io`
- Bucket / Key: `tofu-state` / `homelab/terraform.tfstate`
- Locking: S3 native lockfile (`use_lockfile = true`)

> **Circular Dependency Note:** Because Garage runs inside k3s, OpenTofu cannot reach its remote state during a bare-metal cluster loss. See [Full Cluster Rebuild](runbooks/bootstrap/full-rebuild.md) for the bootstrap sequence.

### Environment & Secretts

Provider credentials and the WireGuard private key live in [`tofu/secrets.sops.env`](../tofu/secrets.sops.env), encrypted to be readable by `u-luca` and `s-gitlab-runner`.

Entering `./tofu/` triggers `tofu/.envrc` which decrypts secrets directly into the shell environment without writing plaintex files to disk:

```sh
# tofu/.envrc
watch_file secrets.sops.env
set -a
source <(sops -d --output-type dotenv secrets.sops.env)
set +a
```

Exported Variables:
- `UNIFI_API_KEY` -> UniFi controller API key
- `PM_API_TOKEN_SECRET` -> Proxmox token secret for `tofu@pam!tofu-token`
- `TF_VAR_wg_server_private_key` -> Unifi Wireguard server private key
- `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` -> Garage S3 state credentials

---

## YAML Data Model

### `hosts.yml`

Single source of truth for physical hosts, virtual IPs and Proxmox VMs. Depending on the fields present, each entry automatically provisions:
- **DNS A Record:** `<host>.eggenberg.io` -> `ip`
- **DNS CNAME Records:** `<cname>.eggenberg.io` -> `<host>.eggenberg.io`
- **DNS Subdomain CNAME Records:** `<subdomain>.<host>.eggenberg.io` -> `<host>.eggenberg.io`
- **Static DHCP Lease:** Created via `unifi_client` whenever `mac` is defined
- **Proxmox VM:** Created via `proxmox_vm_qemu` whenever `type: virtual`

```yaml
# Physical host or VIP
- id: p-storage-1
  type: physical
  host: p-storage-1
  ip: "10.10.10.20"
  mac: "a0:36:9f:bf:18:64" # omit for VIPs like kube-internal / kube-public
  cnames:
    - storage
  subdomains: []
  meta:
    role: storage

# Virtual machine (Proxmox)
- id: v-jellyfin-1
  type: virtual
  host: v-jellyfin-1
  ip: 10.10.20.10
  proxmox:
    template: nixos # or debian
    bios: ovmf
    vlan: public    # resolved to vlan_id & gateway via networks.yml
    memory: 24576
    cpus: 4
    disk_size: "80G"
    tags:
      - media
    pci:            # optional Proxmox Datacenter PCI Resource Mappings
      pci_gpu: "jellyfin_gpu"
      pci_audio: "jellyfin_gpu_audio"
```

### `networks.yml` & `zones.yml`

- `networks.yml` defines VLANs, subnets, gateways and DHCP settings. it provides `vlan_id` & `gateway` lookups for Proxmox VMs.
- `zones.yml` lists the default UniFi firewall zones (`Internal`, `Gateway`, `External`, `Vpn`, `Hotspot`, `Dmz`) so policies can reference them by key

### `firewall_groups.yml`

Reusable `address-group` and `port-group` objects to be referenced by name in `firewall_policies.yml`:

```yaml
groups:
  nas_ip:
    type: address-group
    members:
      - "10.10.10.20"

  smb_nfs_ports:
    type: port-group
    members:
      - "445"
      - "2049"
      - "111"
```

### `firewall_policies.yml`

Zone-based Unifi firewall policies. Supports matching by `ANY`, `IP` (`ip_group` or `ips`), `networks`, `web_domains`, and port matching (`OBJECT` via `port_group` or `SPECIFIC` via `port`).

```yaml
policies:
  jellyfin_allow_sftp:
    name: "Jellyfin -> NAS (SFTP)"
    action: "ALLOW"
    protocol: "tcp"
    create_allow_respond: true
    src:
      zone: "dmz"
      matching_target: "IP"
      ip_group: "jellyfin_ip"
    dst:
      zone: "internal"
      matching_target: "IP"
      ip_group: "nas_ip"
      port_matching_type: "SPECIFIC"
      port: 22
```

### `vpn.yml`

Defines the UniFi Wireguard server (`10.10.99.1/24`, port `51820`) and each peer's `interface_ip` and `public_key`.

---

## Important Details & Caveats

### Firewall Rule Ordering

UniFi evaluates zone-based policies in creation order and exposes no writable index field to the provider. To ensure `BLOCK` (/`REJECT`) rules never override `ALLOW` rules:
1. `main.tf` splits policies into `module.allow_policies` and `module.block_policies` (depending on `allow_policies`).
2. `local.zone_pair_allow_keys` builds a sorted list of all `ALLOW` policy keys per `SRC->DST` zone pair.
3. Each `BLOCK` policy receives this list as `replacement_trigger`, so whenever an `ALLOW` policy is added or removed on a zone pair, All `BLOCK` policies within that pair are re-created, ensuring they land at the bottom of the evaluation order.

### Intentional `ignore_changes` & Safety Guards

Several modules deliberately ignore drift or block destruction to prevent accidental network lockout or VM wipes. Keep those in mind when `tofu plan` shows no diff.

| Module | Lifecycle Rule | Effect |
| :--- | :--- | :--- |
| `modules/network` | `prevent_destroy = true`<br/>`ignore_changes = all` | Networks are locked against changes from OpenTofu. Editing `networks.yml` updates VM lookups (`vlan_id`/`gateway`) only—VLAN changes on UniFi must be applied in the UniFi UI. |
| `modules/firewall_zone` | `ignore_changes = [network_ids]` | Assigning VLANs to UniFi zones is done in the UniFi UI, not in OpenTofu. |
| `modules/vm` | `prevent_destroy = true`<br/>`ignore_changes = [clone, full_clone, sshkeys, tags]` | Existing VMs won't be destroyed or recreated when changing templates, SSH keys, or Proxmox tags in `hosts.yml`. |
| `modules/unifi_client` | `skip_forget_on_destroy = true`<br/>`allow_existing = true` | Removing a host won't purge the client record from UniFi history. |

### Proxmox VM Defaults

All VMs provisioned by OpenTofu share these defaults unless overridden in `hosts.yml`:
- **Node / Storage:** `p-prmx-1` / `zfs-vm-data`
- **Hardware:** `q35` machine, `virtio-scsi-single`, `virtio` NIC on `vmbr0`, QEMU guest agent enabled, `start_at_node_boot = true`, memory ballooning minimum `1024 MiB`
- **Disks:** `virtio0` (`iothread = true`, `discard = true`) + `scsi2` Cloud-Init drive
- **Templates:** `nixos-template` and `debian-cloud-template` (currently manually created on Proxmox; reproducible template builds are a TODO)