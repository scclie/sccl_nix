{ config, lib, pkgs, ... }:
let
  cfg = config.sccl.backup;
  offsite = cfg.resticRepository != null;
  restic = pkgs.writeShellScriptBin "restic-laeradr" ''
    set -eu
    export RESTIC_REPOSITORY=${lib.escapeShellArg cfg.resticRepository}
    export RESTIC_PASSWORD_FILE=${lib.escapeShellArg cfg.resticPasswordFile}
    AWS_ACCESS_KEY_ID=$(${pkgs.coreutils}/bin/cat ${lib.escapeShellArg cfg.resticS3AccessKeyFile})
    AWS_SECRET_ACCESS_KEY=$(${pkgs.coreutils}/bin/cat ${lib.escapeShellArg cfg.resticS3SecretKeyFile})
    export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
    exec ${pkgs.restic}/bin/restic "$@"
  '';
in {
  options.sccl.backup = {
    enable = lib.mkEnableOption "sanoid + restic backups";

    resticRepository = lib.mkOption {
      type = lib.types.nullOr lib.types.nonEmptyStr;
      default = null;
      description = "dedicated restic repository; null keeps offsite backups disabled";
    };

    resticPasswordFile = lib.mkOption {
      type = lib.types.str;
      default = "/run/secrets/restic/password";
      description = "Path to restic password file";
    };

    resticS3AccessKeyFile = lib.mkOption {
      type = lib.types.str;
      default = "/run/secrets/restic/s3-access-key";
      description = "Path to S3 access key file";
    };

    resticS3SecretKeyFile = lib.mkOption {
      type = lib.types.str;
      default = "/run/secrets/restic/s3-secret-key";
      description = "Path to S3 secret key file";
    };
  };

  config = lib.mkIf cfg.enable {
    # Ensure backup dataset exists
    system.activationScripts.backup-dirs = lib.mkAfter ''
      mkdir -p /tank/backups
    '';

    # Sanoid for ZFS snapshots
    services.sanoid = {
      enable = true;
      templates = {
        "frequent" = {
          hourly = 24;
          daily = 7;
          weekly = 4;
          monthly = 3;
          autosnap = true;
          autoprune = true;
        };
        "default" = {
          hourly = 24;
          daily = 7;
          weekly = 4;
          monthly = 3;
          autosnap = true;
          autoprune = true;
        };
      };
      datasets = {
        "tank/root" = {
          useTemplate = [ "frequent" ];
        };
        "tank/data" = {
          useTemplate = [ "default" ];
        };
        "tank/data/minecraft" = {
          useTemplate = [ "default" ];
        };
        # snapshots inside the quota
        "tank/data/mon/prometheus" = lib.mkIf config.sccl.monitoring.enable {
          autosnap = false;
          autoprune = false;
        };
      };
    };

    # Restic offsite backup
    sops.secrets = lib.mkIf offsite (lib.genAttrs [
      "restic/password" "restic/s3-access-key" "restic/s3-secret-key"
    ] (_: { sopsFile = ../../../../secrets/apps.yaml; }));
    environment.systemPackages = lib.optional offsite restic;

    systemd.services.restic-backup = lib.mkIf offsite {
      description = "Restic offsite backup";
      after = [ "network-online.target" "postgresql.service" "sops-install-secrets.service" ];
      requires = [ "postgresql.service" ];
      wants = [ "network-online.target" ];
      path = [ restic config.boot.zfs.package pkgs.util-linux config.services.postgresql.package ];
      serviceConfig = {
        Type = "oneshot";
        RuntimeDirectory = "restic-backup";
        RuntimeDirectoryMode = "0700";
        UMask = "0077";
        TimeoutStartSec = "4h";
      };
      script = builtins.readFile ./backup.sh;
    };

    systemd.timers.restic-backup = lib.mkIf offsite {
      description = "Daily restic backup";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "daily";
        Persistent = true;
      };
    };
  };
}
