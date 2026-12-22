{ config, lib, pkgs, ... }:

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
      networkId = 11;
      database = "comments";
    };
    virtualisation.oci-containers.containers.comments = {
      environment = {
        PORT = toString app.port;
        BIND_ADDRESS = "0.0.0.0";
        TRUSTED_PROXY_IP = "${app.prefix}.1";
      };
      environmentFiles = [ "/etc/nixos/secrets/comments-env" ];
      extraOptions = [
        "--label=com.docker.compose.project=comments"
      ];
    };

    systemd.services."docker-comments" = {
      after = lib.mkAfter [ "sops-install-secrets.service" "comments-db.service" ];
      requires = [ "comments-db.service" ];
    };

    # db init
    systemd.services.comments-db = {
      description = "Create comments PostgreSQL database";
      after = [ "postgresql.service" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        LoadCredential = [
          "db-password:/run/secrets/comments/db-password"
        ];
      };
      script = let
        psql = config.services.postgresql.package;
        asPostgres = "${pkgs.sudo}/bin/sudo -u postgres ${psql}/bin/psql";
      in ''
        DB_PASS="$(cat $CREDENTIALS_DIRECTORY/db-password)"
        ${asPostgres} -tc "SELECT 1 FROM pg_roles WHERE rolname = 'comments'" | ${pkgs.gnugrep}/bin/grep -q 1 || \
          ${asPostgres} -c "CREATE USER comments;"
        ${asPostgres} -c "ALTER USER comments WITH PASSWORD '$DB_PASS';"
        ${asPostgres} -tc "SELECT 1 FROM pg_database WHERE datname = 'comments'" | ${pkgs.gnugrep}/bin/grep -q 1 || \
          ${asPostgres} -c "CREATE DATABASE comments OWNER comments;"
        ${asPostgres} -c "GRANT ALL PRIVILEGES ON DATABASE comments TO comments;"
      '';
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
