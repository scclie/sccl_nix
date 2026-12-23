{ config, lib, pkgs, ... }:
let
  cfg = config.sccl.kanidm;
  migrationVersions = { "1_9" = "1.9.4"; "1_10" = "1.10.5"; };

  migrationPkgs = import pkgs.path {
    system = pkgs.stdenv.hostPlatform.system;
    config.permittedInsecurePackages = [
      "kanidm-with-secret-provisioning-${migrationVersions.${cfg.release}}"
    ];
  };
  package = (if cfg.release == "1_11" then pkgs else migrationPkgs).${"kanidm_${cfg.release}"}.withSecretProvisioning;
in {
  options.sccl.kanidm = {
    enable = lib.mkEnableOption "Kanidm IdP (id.pierdol.ing) and OIDC SSO";
    release = lib.mkOption {
      type = lib.types.enum [ "1_9" "1_10" "1_11" ];
      default = "1_11";
      description = "Kanidm release; older releases are only for sequential database migration.";
    };
    domain = lib.mkOption {
      type = lib.types.str;
      default = "pierdol.ing";
      description = "Parent domain; the IdP lives at id.<domain>.";
    };
  };

  config = lib.mkIf cfg.enable {

    specialisation = lib.mkIf (cfg.release == "1_11") {
      kanidm-1-9.configuration.sccl.kanidm.release = lib.mkForce "1_9";
      kanidm-1-10.configuration.sccl.kanidm.release = lib.mkForce "1_10";
    };
    users.users.kanidm.extraGroups = [ "acme" ];

    networking.hosts.${config.sccl.server.hostIp} = [ "id.${cfg.domain}" ];

    services.kanidm.client.enable = true;
    services.kanidm.client.settings.uri = "https://id.${cfg.domain}";

    sops.secrets."kanidm/admin-password" = {
      sopsFile = ../../../secrets/apps.yaml;
      owner = "kanidm";
      group = "kanidm";
    };
    # matrix (continuwuity) dropped SSO
    # sops.secrets."kanidm/oauth2-continuwuity-secret" = {
    #   sopsFile = ../../../secrets/apps.yaml;
    #   owner = "kanidm";
    #   group = "kanidm";
    # };
    sops.secrets."kanidm/oauth2-grafana-secret" = {
      sopsFile = ../../../secrets/apps.yaml;
      owner = "kanidm";
      group = "kanidm";
    };
    sops.secrets."kanidm/oauth2-oauth2proxy-secret" = {
      sopsFile = ../../../secrets/apps.yaml;
      owner = "kanidm";
      group = "kanidm";
    };
    sops.secrets."kanidm/oauth2-gif-secret" = {
      sopsFile = ../../../secrets/apps.yaml;
      owner = "kanidm";
      group = "kanidm";
    };
    # macc account portal (self-service matrix users)
    sops.secrets."kanidm/oauth2-macc-secret" = {
      sopsFile = ../../../secrets/apps.yaml;
      owner = "kanidm";
      group = "kanidm";
    };
    sops.secrets."oauth2-proxy/cookie-secret" = {
      sopsFile = ../../../secrets/apps.yaml;
      mode = "0400";
      restartUnits = [ "oauth2-proxy.service" ];
    };

    # oauth2-proxy needs to read its own copy of the client secret
    sops.templates."oauth2proxy-client-secret" = {
      content = "${config.sops.placeholder."kanidm/oauth2-oauth2proxy-secret"}";
      mode = "0400";
      restartUnits = [ "oauth2-proxy.service" ];
    };

    # rendered on the host; grafana reads the client secret from its env
    sops.templates."grafana-oidc.env".content =
      "GF_AUTH_GENERIC_OAUTH_CLIENT_SECRET=${config.sops.placeholder."kanidm/oauth2-grafana-secret"}\n";


    # matrix (continuwuity) dropped SSO
    # sops.templates."continuwuity-oidc.env".content =
    #   "CONTINUWUITY_OAUTH__OIDC__CLIENT_SECRET=${config.sops.placeholder."kanidm/oauth2-continuwuity-secret"}\n";

    services.kanidm = {
      server.enable = true;
      inherit package;
      server.settings = {
        bindaddress = "127.0.0.1:8443";
        origin = "https://id.${cfg.domain}";
        domain = "id.${cfg.domain}";
        tls_chain = "/var/lib/acme/wildcard.${cfg.domain}/fullchain.pem";
        tls_key = "/var/lib/acme/wildcard.${cfg.domain}/key.pem";
      };
      provision = {
        enable = true;
        instanceUrl = "https://id.${cfg.domain}";
        acceptInvalidCerts = false;
        idmAdminPasswordFile = config.sops.secrets."kanidm/admin-password".path;
        # matrix (continuwuity) dropped SSO
        # systems.oauth2.continuwuity = {
        #   displayName = "Continuwuity";
        #   originUrl = "https://${cfg.domain}/_continuwuity/oidc/complete";
        #   originLanding = "https://${cfg.domain}";
        #   basicSecretFile = config.sops.secrets."kanidm/oauth2-continuwuity-secret".path;
        # };
        systems.oauth2.grafana = {
          displayName = "Grafana";
          originUrl = "https://grafana.sccl.cc/login/generic_oauth";
          originLanding = "https://grafana.sccl.cc";
          basicSecretFile = config.sops.secrets."kanidm/oauth2-grafana-secret".path;
          scopeMaps."services" = [ "openid" "profile" "email" "groups" ];
          preferShortUsername = true;
          # grafana generic oauth does not send a PKCE challenge
          allowInsecureClientDisablePkce = true;
        };
        # overwriteMembers off so members added via CLI are not wiped
        groups.services = { overwriteMembers = false; };
        groups.grafana_admins = { overwriteMembers = false; };
        groups.gif_admins = { overwriteMembers = false; };
        # who may use the macc account portal (members added via kanidm CLI)
        groups.matrix_users = { overwriteMembers = false; };
        systems.oauth2.oauth2proxy = {
          displayName = "Monitoring SSO";
          originUrl = [
            "https://prometheus.sccl.cc/oauth2/callback"
            "https://loki.sccl.cc/oauth2/callback"
            "https://alertmanager.sccl.cc/oauth2/callback"
            "https://obsi.sccl.cc/oauth2/callback"
          ];
          originLanding = "https://prometheus.sccl.cc";
          basicSecretFile = config.sops.secrets."kanidm/oauth2-oauth2proxy-secret".path;
          scopeMaps."services" = [ "openid" "profile" "email" "groups" ];
          allowInsecureClientDisablePkce = true;
        };
        systems.oauth2.gif = {
          displayName = "gif.sccl.cc";
          originUrl = "https://gif.sccl.cc/api/auth/kanidm/callback";
          originLanding = "https://gif.sccl.cc";
          basicSecretFile = config.sops.secrets."kanidm/oauth2-gif-secret".path;
          preferShortUsername = true;
        };
        systems.oauth2.macc = {
          displayName = "macc (matrix account portal)";
          originUrl = "https://macc.${cfg.domain}/oauth2/callback";
          originLanding = "https://macc.${cfg.domain}";
          basicSecretFile = config.sops.secrets."kanidm/oauth2-macc-secret".path;
          scopeMaps."services" = [ "openid" "profile" "email" "groups" ];
          # oauth2-proxy skips PKCE on first hop
          allowInsecureClientDisablePkce = true;
        };
      };
    };

    systemd.services.kanidm = {
      after = [ "nginx.service" ];
      wants = [ "nginx.service" ];
    };

    services.nginx.virtualHosts."id.${cfg.domain}" = {
      forceSSL = true;
      sslCertificate = "/var/lib/acme/wildcard.${cfg.domain}/fullchain.pem";
      sslCertificateKey = "/var/lib/acme/wildcard.${cfg.domain}/key.pem";
      locations."/" = {
        proxyPass = "https://127.0.0.1:8443";
        proxyWebsockets = true;
        extraConfig = ''
          proxy_ssl_verify off;
          proxy_buffering off;
        '';
      };
    };

    # kanidm-provision cannot target the builtin idm_all_persons in scopeMaps
    systemd.services.kanidm-oauth-scopes = {
      description = "kanidm: allow idm_all_persons to sign in to gif/macc";

      script = ''
        export KANIDM_URL=https://id.${cfg.domain}
        export KANIDM_PASSWORD="$(cat ${config.sops.secrets."kanidm/admin-password".path})"
        KANIDM=${lib.getExe' package "kanidm"}
        "$KANIDM" login --name idm_admin
        "$KANIDM" system oauth2 update-scope-map gif idm_all_persons openid profile email groups
        "$KANIDM" system oauth2 update-scope-map macc idm_all_persons openid profile email groups
      '';
    };
  };
}
