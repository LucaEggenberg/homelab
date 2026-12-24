{ config, ... }: {
  sops.secrets."restic/password" = {
    sopsFile = ../../secrets/jellyfin/backups.yaml;
  };
  sops.secrets."restic/sftp_key" = {
    sopsFile = ../../secrets/jellyfin/backups.yaml;
    mode = "0400";
  };

  my.appBackups = {
    jobs.jellyfin = {
      paths = [ "/var/lib/jellyfin" ];
      exclude = [
        "/var/lib/jellyfin/transcodes"
        "/var/lib/jellyfin/cache"
      ];
      stopServices = [ "jellyfin.service" ];
      passwordFile = config.sops.secrets."restic/password".path;
      sshKeyFile = config.sops.secrets."restic/sftp_key".path;
      startAt = "03:00";
    };
  };
}