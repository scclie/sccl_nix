{ config, lib, pkgs, ... }:
let
  inherit (lib) mkOption types;
  apps = config.sccl.oci.apps;
  databaseApps = lib.sort (a: b: a.networkId < b.networkId)
    (builtins.filter (app: app.database != null) (builtins.attrValues apps));
  appType = types.submodule ({ name, config, ... }: {
    options = {
      repository = mkOption { type = types.strMatching "[a-z0-9][a-z0-9._-]*"; default = name; };
      uid = mkOption { type = types.ints.positive; };
      port = mkOption { type = types.port; };
      healthPath = mkOption { type = types.strMatching "/[a-zA-Z0-9/_-]+"; };
      autoRollback = mkOption {
        type = types.bool;
        default = false;
        description = "restore the last accepted image on failure; requires backwards-compatible storage";
      };
      upstream = mkOption {
        type = types.str;
        readOnly = true;
        default = "http://127.0.0.1:${toString config.port}";
      };
      networkId = mkOption {
        type = types.ints.between 0 255;
        description = "n in 172.30.n.0/24";
      };
      prefix = mkOption { type = types.str; readOnly = true; default = "172.30.${toString config.networkId}"; };
      bridge = mkOption { type = types.strMatching "[a-zA-Z0-9_-]{1,15}"; default = "br-${name}"; };
      hostPorts = mkOption {
        type = types.listOf types.port;
        default = [];
        description = "host tcp ports open to this bridge";
      };
      database = mkOption {
        type = types.nullOr (types.strMatching "[a-z_][a-z0-9_]*");
        default = null;
        description = "postgres access from app ip, db name = role";
      };
      migrationUnit = mkOption { type = types.nullOr (types.strMatching "[a-z0-9-]+\\.service"); default = null; };
      memoryMiB = mkOption { type = types.ints.positive; default = 768; };
      cpus = mkOption { type = types.ints.positive; default = 2; };
      pids = mkOption { type = types.ints.positive; default = 256; };
    };
  });
  uniqueField = field: {
    assertion = lib.allUnique (map (app: app.${field}) (builtins.attrValues apps));
    message = "sccl.oci.apps: duplicate ${field}";
  };
in {
  options.sccl.oci.apps = mkOption {
    type = types.attrsOf appType;
    default = {};
    description = "oci apps deployed via forgejo";
  };

  config = lib.mkIf config.sccl.server.enable {
    assertions = map uniqueField [ "uid" "networkId" "bridge" "port" "repository" ] ++ [{
      assertion = lib.all (name: builtins.match "[a-z0-9][a-z0-9-]*" name != null) (builtins.attrNames apps);
      message = "sccl.oci.apps: use lowercase letters, digits and hyphens for service names.";
    } {
      assertion = apps == {} || config.sccl.forgejo.enable;
      message = "sccl.oci.apps needs the Forgejo registry and deployment services.";
    } {
      assertion = lib.all (app: !app.autoRollback || app.migrationUnit == null) (builtins.attrValues apps);
      message = "sccl.oci.apps: automatic rollback with a migration unit is unsafe";
    }];

    virtualisation.oci-containers.containers = lib.mapAttrs (name: app:
      let uid = toString app.uid; port = toString app.port; in {
        image = "10.69.0.17:5000/scclie/${app.repository}:main";
        autoStart = true;
        pull = "never";
        user = "${uid}:${uid}";
        ports = [ "127.0.0.1:${port}:${port}" ];
        environment = {
          SSL_CERT_FILE = "/etc/ssl/certs/ca-certificates.crt";
          CURL_CA_BUNDLE = "/etc/ssl/certs/ca-certificates.crt";
          REQUESTS_CA_BUNDLE = "/etc/ssl/certs/ca-certificates.crt";
        };
        volumes = [ "${config.security.pki.caBundle}:/etc/ssl/certs/ca-certificates.crt:ro" ];
        extraOptions = [
          "--network=sccl-${name}"
          "--ip=${app.prefix}.2"
          "--cap-drop=ALL"
          "--security-opt=no-new-privileges:true"
          "--pids-limit=${toString app.pids}"
          "--memory=${toString app.memoryMiB}m"
          "--cpus=${toString app.cpus}"
          "--read-only"
          "--tmpfs=/tmp:rw,nosuid,nodev,noexec,size=64m"
        ];
      }) apps;

    # keep pg_hba order or postgres restarts for fuck all
    services.postgresql.authentication = lib.mkIf (databaseApps != []) (lib.mkAfter (
      lib.concatMapStrings (app:
        "host ${app.database} ${app.database} ${app.prefix}.2/32 scram-sha-256\n"
      ) databaseApps
    ));
    networking.firewall.interfaces = lib.mapAttrs' (_: app:
      lib.nameValuePair app.bridge {
        allowedTCPPorts = lib.optional (app.database != null) 5432 ++ app.hostPorts;
      }
    ) (lib.filterAttrs (_: app: app.database != null || app.hostPorts != []) apps);

    systemd.services = lib.mapAttrs' (name: app:
      lib.nameValuePair "docker-${name}" {
        unitConfig.ConditionPathExists = "!/var/lib/sccl-deploy-${name}/blocked";
        requires = lib.optional (app.migrationUnit != null) app.migrationUnit;
        after = lib.optional (app.migrationUnit != null) app.migrationUnit;
        serviceConfig = { Restart = lib.mkForce "always"; RestartSec = "5s"; };
      }
    ) apps // lib.mapAttrs' (name: app:
      let
        consumers = [ "docker-${name}.service" ] ++ lib.optional (app.migrationUnit != null) app.migrationUnit;
      in lib.nameValuePair "sccl-network-${name}" {
        requires = [ "docker.service" ];
        after = [ "docker.service" ];
        before = consumers;
        requiredBy = consumers;
        serviceConfig = { Type = "oneshot"; RemainAfterExit = true; };
        script = ''
          ${pkgs.docker}/bin/docker network inspect sccl-${name} >/dev/null 2>&1 || \
            ${pkgs.docker}/bin/docker network create \
              --subnet ${app.prefix}.0/24 --opt com.docker.network.bridge.name=${app.bridge} sccl-${name}
          ${pkgs.iptables}/bin/iptables -C DOCKER-USER -i ${app.bridge} -d 10.69.0.17/32 -p tcp --dport 5000 -j REJECT 2>/dev/null || \
            ${pkgs.iptables}/bin/iptables -I DOCKER-USER 1 -i ${app.bridge} -d 10.69.0.17/32 -p tcp --dport 5000 -j REJECT
        '';
      }
    ) apps;
  };
}
