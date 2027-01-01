# Adding a VM (Proxmox + NixOS)

VMs are provisioned declaratively through OpenTofu ([`tofu/data/hosts.yml`](../../../tofu/data/hosts.yml)) and configured via the NixOS flake ([`nixos/flake.nix`](../../../nixos/flake.nix)).

## 1. Define the VM & Network Rules in OpenTofu

1. Add a `type: virtual` entry to [`tofu/data/hosts.yml`](../../../tofu/data/hosts.yml):
   ```yaml
   - id: v-<name>-1
     type: virtual
     host: v-<name>-1
     ip: 10.10.20.<x>
     proxmox:
       template: nixos # nixos or debian
       bios: ovmf
       vlan: public    # private or public (from networks.yml)
       memory: 4096
       cpus: 2
       disk_size: "40G"
       tags:
         - <tag>
   ```
   This automatically creates the Proxmox VM and its internal DNS A record (`v-<name>-1.eggenberg.io`).

2. If the VM sits in `public` (`DMZ`) and needs to reach `p-storage-1` (`Internal`) for NFS/SMB or SFTP backups, or needs inbound forwarding from k3s, add an IP group in [`tofu/data/firewall_groups.yml`](../../../tofu/data/firewall_groups.yml) and `ALLOW` rules in [`tofu/data/firewall_policies.yml`](../../../tofu/data/firewall_policies.yml).

3. Provision the VM:
   ```sh
   cd tofu
   tofu plan
   tofu apply
   ```

4. Confirm SSH access via Cloud-Init (`ssh luca@v-<name>-1.eggenberg.io`).

---

## 2. Configure NixOS

1. Create `nixos/hosts/v-<name>-1/default.nix` setting `networking.hostName = "v-<name>-1";` and the service config.
2. Add the host to `nixos/flake.nix` with `baseModules ++ [ ./hosts/v-<name>-1 ./modules/proxmox-vm ]` (add `./modules/restic-backups` if stateful, and pass `unstable` via `specialArgs` if needed).
3. Stage the new files (`git add nixos/hosts/v-<name>-1`) and apply the configuration (see [NixOS Operations](./nixos.md)).

---

## 3. Set Up Secrets (If Needed)

1. Generate a service Ed25519 key in 1Password, add `s-<name>` and its `creation_rules` entry to `.sops.yaml`, and push the derived `age` private key to `/var/lib/sops/keys.txt` on the VM.
2. See [Secrets Management](secrets.md) for the exact commands.

---

## 4. Set Up Restic Backups (Stateful VMs)

If the VM holds persistent state, follow the `my.appBackups` pattern:

1. Generate a dedicated SFTP keypair:
   ```sh
   ssh-keygen -t ed25519 -N "" -C "backup-<app>" -f /tmp/sftp_key
   mkdir -p nixos/secrets/<app>
   cp /tmp/sftp_key.pub nixos/secrets/<app>/sftp.pub
   ```
2. Create `nixos/secrets/<app>/backups.yaml` with `sops`:
   ```yaml
   restic:
     password: "<strong-random-password>"
     sftp_key: |
       -----BEGIN OPENSSH PRIVATE KEY-----
       ...
       -----END OPENSSH PRIVATE KEY-----
   ```
   Remove `/tmp/sftp_key` after saving.
3. Configure TrueNAS (`p-storage-1`):
   - Create dataset `/mnt/Storage/backups/<app>` (inheriting `Storage/backups` snapshots & replication).
   - Create user `backup-<app>` (home directory `/mnt/Storage/backups/<app>`, auxiliary group `restic-backups`), and set ownership on the dataset.
   - Add the public key to the user's Authorized Keys with `restrict,command="internal-sftp"`.
4. Create `nixos/hosts/v-<name>-1/backups.nix`, import it in `default.nix`, rebuild NixOS, and test a manual run:
   ```sh
   ssh luca@v-<name>-1.eggenberg.io 'sudo systemctl start restic-backups-<app>'
   ```

---

## 5. Expose Externally (Optional)

If the VM needs HTTPS ingress via Traefik, follow Option B in [Adding a Service](add-service.md).