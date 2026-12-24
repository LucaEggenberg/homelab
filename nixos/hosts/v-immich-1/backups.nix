{ config, pkgs, ... }:
let
  stagingDir = "/var/backup/immich";
  pgBin = "${config.services.postgresql.package}/bin";
in
{
  sops.secrets."restic/password" = {
    sopsFile = ../../secrets/immich/backups.yaml;
  };
  sops.secrets."restic/sftp_key" = {
    sopsFile = ../../secrets/immich/backups.yaml;
    mode = "0400";
  };

  systemd.tmpfiles.rules = [
    "d ${stagingDir} 0700 root root -"
  ];

  my.appBackups = {
    jobs.immich = {
      paths = [ stagingDir ];
      passwordFile = config.sops.secrets."restic/password".path;
      sshKeyFile = config.sops.secrets."restic/sftp_key".path;

      startAt = "02:30";

      preBackupScript = ''
        install -d -m 0700 ${stagingDir}

        # Record versions for clean DR matching
        {
          echo "immich=${config.services.immich.package.version}"
          echo "postgresql=${config.services.postgresql.package.version}"
        } > ${stagingDir}/versions.txt

        # Dump Immich database cleanly as plain SQL for optimal Restic deduplication
        ${pkgs.sudo}/bin/sudo -u postgres \
          ${pgBin}/pg_dump --clean --if-exists --dbname=immich \
          > ${stagingDir}/immich.sql
      '';

      postBackupScript = ''
        rm -f ${stagingDir}/immich.sql
      '';
    };
  };
}