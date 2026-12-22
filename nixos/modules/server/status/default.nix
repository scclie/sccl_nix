{ config, lib, pkgs, ... }:
let
  cfg = config.sccl.status;
  data = "/tank/mon/gatus";
  storageRules = pkgs.writeText "gatus-storage.conf" ''
    d ${data} 0700 gatus gatus -
    z ${data}/db 0600 gatus gatus -
    z ${data}/db-wal 0600 gatus gatus -
    z ${data}/db-shm 0600 gatus gatus -
    z ${data}/db-journal 0600 gatus gatus -
  '';
  prepareStorage = pkgs.writeShellScript "gatus-storage" ''
    set -euo pipefail
    export PATH=${lib.makeBinPath [ pkgs.coreutils pkgs.systemd ]}
    # sqlite keeps the good shit in the wal. copy it while gatus is down.
    backup=${data}-before-hardening
    files=( ${data}/db{,-wal,-shm,-journal} )
    if [[ -O ${data}/db && -f ${data}/db && ! -e "$backup" ]]; then
      tmp=$(mktemp -d "$backup.XXXXXX")
      trap 'rm -rf -- "$tmp"' EXIT
      for file in "''${files[@]}"; do
        if [[ -f "$file" ]]; then
          cp -P -- "$file" "$tmp/"
        fi
      done
      mv -T -- "$tmp" "$backup"
      trap - EXIT
    fi
    # tmpfiles refuses gatus -> root transitions, including wal files after rollback
    for file in "''${files[@]}"; do
      if [[ -f "$file" ]]; then
        chown -h --from=root gatus:gatus "$file"
      fi
    done
    systemd-tmpfiles --create ${storageRules}
  '';

  gatusConfig = {
    web = {
      address = "127.0.0.1";
      port = 8080;
    };
    ui = {
      dark-mode = true;
      custom-css = builtins.readFile ./gatus-nord-sccl.css;
    };
    storage = {
      type = "sqlite";
      path = "${data}/db";
    };
    endpoints = map (ep: {
      name = ep.name;
      url = ep.url;
      interval = ep.interval;
      client = {
        timeout = "20s";
      };
      conditions = ep.conditions;
    } // lib.optionalAttrs (ep.group != "") { group = ep.group; }) cfg.endpoints;
  };

  gatusConfigFile = pkgs.writeText "gatus-config.yaml" (builtins.toJSON gatusConfig);
in {
  options.sccl.status = {
    enable = lib.mkEnableOption "Gatus public status page";

    endpoints = lib.mkOption {
      type = lib.types.listOf (lib.types.submodule {
        options = {
          name = lib.mkOption { type = lib.types.str; };
          group = lib.mkOption {
            type = lib.types.str;
            default = "";
            description = "Group shown as a section header in the Gatus UI";
          };
          url = lib.mkOption { type = lib.types.str; };
          interval = lib.mkOption {
            type = lib.types.str;
            default = "1m";
          };
          conditions = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [
              "[STATUS] == 200"
              "[RESPONSE_TIME] < 20000" # cf proxy timeouts
            ];
            description = "Gatus success conditions for this endpoint";
          };
        };
      });
      default = [];
      description = "Endpoints to monitor";
    };
  };

  config = lib.mkIf cfg.enable {
    users.groups.gatus = {};
    users.users.gatus = { isSystemUser = true; group = "gatus"; };

    systemd.services.gatus = {
      description = "Gatus status page";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      unitConfig.RequiresMountsFor = data;
      unitConfig.AssertPathIsMountPoint = "/tank/mon";
      serviceConfig = (import ../network-sandbox.nix) // {
        User = "gatus";
        Group = "gatus";
        ExecStartPre = "+${prepareStorage}";
        ReadWritePaths = [ data ];
        ExecStart = "${pkgs.gatus}/bin/gatus";
        Restart = "always";
        RestartSec = 5;
      };
      environment = {
        GATUS_CONFIG_PATH = "${gatusConfigFile}";
      };
    };

    # Serve Cascadia Code (deployed by forgejo-theme.service) on this origin
    services.nginx.virtualHosts."status.${config.sccl.server.domain}" = {
      locations."/assets/fonts/" = {
        alias = "/tank/forgejo/custom/public/assets/fonts/";
        extraConfig = ''
          add_header Cache-Control "public, max-age=31536000, immutable";
        '';
      };
    };

    # Expose via nginx proxy
    sccl.proxy.sites = {
      status = {
        upstream = "http://127.0.0.1:8080";
      };
    };
  };
}
