# Restoring Restic Snapshots

Stateful NixOS hosts configured with `my.appBackups` ([`nixos/modules/restic-backups/default.nix`](../../../nixos/modules/restic-backups/default.nix)) back up via SFTP to `p-storage-1` (`/mnt/Storage/backups/<job>/repo`).

Because `createWrapper = true` is enabled in the module, every configured host automatically gets a pre-configured wrapper binary: `restic-<job>` (e.g. `restic-immich`, `restic-jellyfin`).

---

## 1. Inspect Available Snapshots

SSH into the target host and list snapshots using its wrapper (run as `root` so it can read the `sops-nix` secrets):

```sh
sudo restic-<job> snapshots
```

To Inspect the files inside a specific snapshot before restoring:

```sh
sudo restic<job> ls <snapshot-id>
```

(Use `latest` instead of `<snapshot-id>` for the most recent snapshot.)

---

## 2. Restore by Backup Pattern

### Pattern A: File-Backed State (e.g. `v-jellyfin-1`)

Used for services backed up via `stopServices` directly from `/var/lib/<service>`.

1. Stop the service:
   ```sh
   sudo systemctl stop <service>
   ```
2. Move current state aside (safety net):
   ```sh
   sudo mv /var/lib/<service> /var/lib/<service>.old
   ```
3. Restore snapshot:
   ```sh
   sudo restic-<job> restore <snapshot-id> --target /
   ```
4. Verify ownership & permissions (match the UID/GID in the host's `default.nix`, e.g. `865:865` for Jellyfin):
   ```sh
   sudo chown -R <user>:<group> /var/lib/<service>
   ```
5. Start and verify:
   ```sh
   sudo systemctl start <service>.service
   sudo journalctl -u <service>.service -n 50 --no-pager
   ```
6. Remove `/var/lib/<service>.old` once confirmed working.

---

### Pattern B: PostgreSQL Dump + NFS Media (e.g. `v-immich-1`)

Used for services backed up via `preBackupScript` (staging directory containing `versions.txt` and `<db>.sql`).

1. Restore the backup staging directory to `/tmp/restore`:
   ```sh
   sudo mkdir -p /tmp/restore
   sudo restic-<job> restore <snapshot-id> --target /tmp/restore
   ```
2. Check version compatibility:
   ```sh
   cat /tmp/restore/var/backup/<job>/versions.txt
   ```
   Verify the installed app and PostgreSQL major version match (especially during a full rebuid, pin `nixpkgs-unstable` to the matching commit if a breaking schema change occured).
3. Verify the NFS data mount is healthy (e.g., `/mnt/share/photos` → `/var/lib/immich/library` for Immich):
   ```sh
   findmnt /mnt/share
   ls -la /var/lib/immich/library
   ```
4. Stop the application services (keep `postgresql.service` running):
   ```sh
   sudo systemctl stop immich-server.service immich-microservices.service immich-machine-learning.service
   ```
5. Restore the SQL dump (dumps are generated with `pg_dump --clean --if-exists`):
   ```sh
   sudo -u postgres psql --dbname=<dbname> < /tmp/restore/var/backup/<job>/<dbname>.sql
   ```
6. Clean up & restart:
   ```sh
   sudo rm -rf /tmp/restore
   sudo systemctl start immich-server.service immich-microservices.service immich-machine-learning.service
   ```

---

## 3. Restoring Without the NixOS Wrapper (Fresh Host / Emergency)

IF you need to inspect or pull a snapshot from a host before NixOS has configured `restic-<job>`, decrypt `nixos/secrets/<app>/backups.yaml` locally and pass the repository options directly:

```sh
export RESTIC_REPOSITORY="sftp:backup-<app>@10.10.10.20:/mnt/Storage/backups/<app>/repo"
export RESTIC_PASSWORD_FILE="/tmp/restic.pass"

restic -o sftp.command="ssh backup-<app>@10.10.10.20 -i /tmp/sftp_key -o StrictHostKeyChecking=yes -s sftp" snapshots
```