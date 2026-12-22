{ pkgs, host }:
let
  c = host.config;
  apps = c.sccl.oci.apps;
  sample = builtins.head (builtins.attrValues apps);
  conflicting = host.extendModules {
    modules = [{
      sccl.oci.apps.conflict = {
        inherit (sample) uid networkId port bridge repository healthPath;
      };
      containers.conflict.scclAddress = c.containers.git-ct.scclAddress;
    }];
  };
  rejected = message: pkgs.lib.any (a: !a.assertion && a.message == message) conflicting.config.assertions;
  checkApp = name: app:
    let
      container = c.virtualisation.oci-containers.containers.${name};
      service = c.systemd.services."docker-${name}";
    in
    assert pkgs.lib.all (pkgs.lib.hasPrefix "127.0.0.1:") container.ports;
    assert pkgs.lib.all (flag: builtins.elem flag container.extraOptions) [
      "--read-only" "--cap-drop=ALL" "--security-opt=no-new-privileges:true"
    ];
    assert app.migrationUnit == null || builtins.elem app.migrationUnit service.requires;
    assert app.database == null || builtins.elem 5432 c.networking.firewall.interfaces.${app.bridge}.allowedTCPPorts;
    true;
in
assert builtins.all (name: checkApp name apps.${name}) (builtins.attrNames apps);
assert !c.containers.mail.ephemeral && !c.containers.vaultwarden-ct.ephemeral;
assert rejected "sccl.oci.apps: duplicate repository";
assert rejected "sccl.oci.apps: duplicate uid";
assert rejected "sccl.oci.apps: duplicate port";
assert rejected "sccl.oci.apps: duplicate networkId";
assert rejected "sccl.oci.apps: duplicate bridge";
assert rejected "containers: duplicate scclAddress";
pkgs.runCommand "laeradr-containers" {} "touch $out"
