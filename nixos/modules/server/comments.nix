{ config, lib, ... }:

let
  cfg = config.sccl.comments;
  app = config.sccl.oci.apps.comments;
in
{
  options.sccl.comments = {
    enable = lib.mkEnableOption "comments.pierdol.ing API service";
  };

  config = lib.mkIf cfg.enable {
    # secrets
    sops.secrets."comments/db-password" = {
      sopsFile = ../../../secrets/db.yaml;
      restartUnits = [ "comments-db.service" ];
    };

    sops.secrets."comments/matrix-bot-token" = {
      sopsFile = ../../../secrets/apps.yaml;
    };

    sops.secrets."comments/matrix-room-id" = {
      sopsFile = ../../../secrets/apps.yaml;
    };

    sops.secrets."comments/api-secret" = {
      sopsFile = ../../../secrets/apps.yaml;
    };

    sops.templates."comments-env" = {
      restartUnits = [ "docker-comments.service" ];
      content = ''
        DATABASE_URL=postgresql://comments:${config.sops.placeholder."comments/db-password"}@10.69.0.1:5432/comments
        MATRIX_HOMESERVER=https://pierdol.ing
        MATRIX_BOT_TOKEN=${config.sops.placeholder."comments/matrix-bot-token"}
        MATRIX_ROOM_ID=${config.sops.placeholder."comments/matrix-room-id"}
        BOT_SECRET=${config.sops.placeholder."comments/api-secret"}
      '';
      path = "/etc/nixos/secrets/comments-env";
      mode = "0400";
    };

    # usr
    users.users.comments = {
      isSystemUser = true;
      group = "comments";
    };
    users.groups.comments = {};

    # container
    sccl.oci.apps.comments = {
      uid = 20902;
      port = 3000;
      healthPath = "/health";
      autoRollback = true;
      networkId = 11;
      database = "comments";
    };
    virtualisation.oci-containers.containers.comments = {
      environment = {
        PORT = toString app.port;
        BIND_ADDRESS = "0.0.0.0";
        TRUSTED_PROXY_IP = "${app.prefix}.1";
      };
      environmentFiles = [ config.sops.templates."comments-env".path ];
      extraOptions = [
        "--label=com.docker.compose.project=comments"
      ];
    };

    systemd.services."docker-comments" = {
      after = lib.mkAfter [ "sops-install-secrets.service" "comments-db.service" ];
      requires = [ "comments-db.service" ];
    };

    # db init
    systemd.services.comments-db = import ./containers/postgres.nix {
      inherit config;
      inherit (app) database;
      passwordFile = config.sops.secrets."comments/db-password".path;
    };

    # nginx
    services.nginx.virtualHosts."comments.pierdol.ing" = {
      forceSSL = true;
      enableACME = false;
      sslCertificate = "/var/lib/acme/wildcard.pierdol.ing/fullchain.pem";
      sslCertificateKey = "/var/lib/acme/wildcard.pierdol.ing/key.pem";

      locations."/" = {
        proxyPass = app.upstream;
        proxyWebsockets = true;
      };
    };

    # dns
    services.powerdns.extraConfig = ''
      # comments.pierdol.ing A record
    '';
  };
}
