{ config, lib, pkgs, ... }:

let
  cfg = config.my.appBackups;
in
{
  options.my.appBackups = {
    nasHost = lib.mkOption {
      type = lib.types.str;
      default = "10.10.10.20";
      description = "TrueNAS IP or hostname for SFTP backup repositories";
    };

    nasHostPublicKey = lib.mkOption {
      type = lib.types.str;
      default = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEDedU68hEllgdOe5/NNVjVo0pQCMGSSKOO2tz+dw651";
      description = "TrueNAS ssh-ed25519 public host key";
    };

    basePath = lib.mkOption {
      type = lib.types.str;
      default = "/mnt/Storage/backups";
      description = "Parent dataset path on TrueNAS";
    };

    onFailure = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Systemd units triggered if any backup job fails";
    };

    jobs = lib.mkOption {
      default = { };
      type = lib.types.attrsOf (lib.types.submodule ({ name, ... }: {
        options = {
          paths = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            description = "Paths to include in the Restic snapshot";
          };

          exclude = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "Paths or patterns to exclude";
          };

          passwordFile = lib.mkOption {
            type = lib.types.path;
            description = "Path to the sops-nix decrypted Restic repository password";
          };

          sshKeyFile = lib.mkOption {
            type = lib.types.path;
            description = "Path to the sops-nix decrypted Ed25519 SSH private key";
          };

          sftpUser = lib.mkOption {
            type = lib.types.str;
            default = "backup-${name}";
            description = "TrueNAS SFTP username for this backup job";
          };

          stopServices = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "Systemd units to stop before backup and restart unconditionally afterward";
          };

          preBackupScript = lib.mkOption {
            type = lib.types.lines;
            default = "";
            description = "Optional commands to run before Restic starts (e.g., DB dump)";
          };

          postBackupScript = lib.mkOption {
            type = lib.types.lines;
            default = "";
            description = "Optional cleanup commands to run after Restic finishes";
          };

          startAt = lib.mkOption {
            type = lib.types.str;
            default = "03:00";
            description = "Systemd OnCalendar schedule";
          };
        };
      }));
    };
  };

  config = lib.mkIf (cfg.jobs != { }) {
    # Pin TrueNAS host key system-wide so root's automated SFTP never fails host verification
    programs.ssh.knownHosts."truenas-backup" = {
      hostNames = [ cfg.nasHost ];
      publicKey = cfg.nasHostPublicKey;
    };

    services.restic.backups = lib.mapAttrs (name: job:
      let
        stopCmd = lib.optionalString (job.stopServices != [ ]) ''
          ${pkgs.systemd}/bin/systemctl stop ${lib.escapeShellArgs job.stopServices}
        '';
        startCmd = lib.optionalString (job.stopServices != [ ]) ''
          ${pkgs.systemd}/bin/systemctl start ${lib.escapeShellArgs job.stopServices}
        '';
      in
      {
        initialize = true;
        createWrapper = true;

        repository = "sftp:${job.sftpUser}@${cfg.nasHost}:${cfg.basePath}/${name}/repo";
        passwordFile = job.passwordFile;

        extraOptions = [
          "sftp.command='${pkgs.openssh}/bin/ssh ${job.sftpUser}@${cfg.nasHost} -i ${job.sshKeyFile} -o BatchMode=yes -o StrictHostKeyChecking=yes -s sftp'"
        ];

        paths = job.paths;
        exclude = job.exclude;

        extraBackupArgs = [
          "--one-file-system"
          "--exclude-caches"
        ];

        # Runs before backup; fails fast if pre-hook or service stop fails
        backupPrepareCommand = lib.mkIf (job.stopServices != [ ] || job.preBackupScript != "") ''
          set -euo pipefail
          ${stopCmd}
          ${job.preBackupScript}
        '';

        # Runs as ExecStopPost — guarantees services restart even if backup fails
        backupCleanupCommand = lib.mkIf (job.stopServices != [ ] || job.postBackupScript != "") ''
          ${job.postBackupScript}
          ${startCmd}
        '';

        pruneOpts = [
          "--keep-daily 7"
          "--keep-weekly 4"
          "--keep-monthly 12"
        ];
        
        runCheck = true;
        checkOpts = [ "--read-data-subset=5%" ];

        timerConfig = {
          OnCalendar = job.startAt;
          Persistent = true;
          RandomizedDelaySec = "10m";
        };
      }
    ) cfg.jobs;

    systemd.services = lib.mkIf (cfg.onFailure != [ ]) (
      lib.mapAttrs' (name: _:
        lib.nameValuePair "restic-backups-${name}" {
          unitConfig.OnFailure = cfg.onFailure;
        }
      ) cfg.jobs
    );
  };
}