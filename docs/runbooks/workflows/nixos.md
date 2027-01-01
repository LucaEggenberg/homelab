# NixOS Operations

All hosts build from the single flake at [`nixos/flake.nix`](../../../nixos/flake.nix).

## 1. Rebuilding a Host

### From NixOS

```sh
cd nixos
nixos-rebuild switch --flake .#<host> --target-host luca@<host>.eggenberg.io --use-remote-sudo
```

### From macOS (or any Non-NixOS with Nix installed)

Because macOS cannot natively compile `x86_64-linux` derivations, delegate the build to the target host over SSH:

```sh
cd nixos
nix run nixpkgs#nixos-rebuild -- switch \
  --flake .#<host> \
  --target-host luca@<host>.eggenberg.io \
  --build-host luca@<host>.eggenberg.io \
  --use-remote-sudo
```

> **Tip:** Replace `switch` with `test` to try changes without creating a boot entry (a reboot rolls back), or `boot` to apply on the next reboot (useful for kernel/NVIDIA/systemd upgrades).

---

## 2. Updating Flake Inputs & Releases

```sh
cd nixos

# Update all inputs (nixpkgs, nixpkgs-unstable, sops-nix)
nix flake update

# Or update a single input (e.g. unstable apps only)
nix flake update nixpkgs-unstable
```

Test on one non-critical host first before rolling out across `p-kube-1,2,3` (for k3s nodes, rebuild one node at a time and verify `kubectl get nodes` shows `Ready` before moving to the next).

For major NixOS release bumps (e.g. `nixos-26.11` → `nixos-27.05`), update the branch in `nixos/flake.nix`, run `nix flake update`, and review release notes for breaking module changes. Do **not ever** bump `system.stateVersion` in `nixos/modules/system/nix.nix`.

---

## 3. Onboarding a New NixOS Host

1. Create `nixos/hosts/<host>/default.nix` setting `networking.hostName = "<host>";` (plus `hardware-configuration.nix` for physical hosts).
2. Register the host in `nixos/flake.nix` under `nixosConfigurations`, combining `baseModules` with the appropriate role modules (`physical` or `proxmox-vm`, `kubernetes`, `nutclient`, `restic-backups`, etc.).
3. Stage new files in Git (`git add nixos/hosts/<host>`), flakes ignore untracked files.
4. If the host consumes SOPS secrets, deploy the relevant domain/service key to `/var/lib/sops/keys.txt` (see [Secrets Management](secrets.md)).
5. Run the initial `nixos-rebuild switch` against the host's IP/hostname.

---

## 4. Quick Health Checks

```sh
# Check failed systemd units
ssh luca@<host> 'systemctl --failed'

# Check Restic backup timers & last run (stateful VMs)
ssh luca@<host> 'systemctl list-timers "restic-*"'
ssh luca@<host> 'journalctl -u restic-backups-<job>.service -n 50 --no-pager'
```