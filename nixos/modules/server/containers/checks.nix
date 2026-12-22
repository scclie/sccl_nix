{ pkgs, host }:
let
  c = host.config;
  apps = c.sccl.oci.apps or {};
  conflicting = host.extendModules {
    modules = [{
      sccl.oci.apps.conflict = {
        uid = 20904;
        networkId = 10;
        port = 3000;
        bridge = "br-mine";
        repository = "gif";
      };
      containers.conflict.scclAddress = "10.69.0.10";
    }];
  };
  rejected = message: pkgs.lib.any (a: !a.assertion && a.message == message) conflicting.config.assertions;
  checkApp = name: repo: uid: port: subnet:
    let
      container = c.virtualisation.oci-containers.containers.${name};
      deploy = c.systemd.services."sccl-deploy-${name}";
    in
    assert container.image == "10.69.0.17:5000/scclie/${repo}:main";
    assert container.user == "${uid}:${uid}";
    assert container.pull == "never";
    assert container.ports == [ "127.0.0.1:${port}:${port}" ];
    assert pkgs.lib.all (flag: builtins.elem flag container.extraOptions) [
      "--ip=172.30.${subnet}.2" "--network=sccl-${name}" "--read-only"
      "--cap-drop=ALL" "--memory=768m" "--security-opt=no-new-privileges:true"
    ];
    assert pkgs.lib.hasInfix "image=10.69.0.17:5000/scclie/${repo}\n" deploy.script;
    assert (pkgs.lib.hasInfix "restart mine-platform-migrate.service" deploy.script) == (name == "mine-platform");
    true;
  checkGuest = name: ip: ephemeral:
    let guest = c.containers.${name}; in
    assert (guest.scclAddress or null) == "10.69.0.${ip}";
    assert guest.localAddress == "10.69.0.${ip}" && guest.hostBridge == "br-svc";
    assert guest.autoStart && guest.privateNetwork && guest.ephemeral == ephemeral;
    true;
in
assert builtins.attrNames apps == [ "comments" "gifs" "macc" "mine-platform" ];
assert checkApp "comments" "comments" "20902" "3000" "11";
assert checkApp "gifs" "gif" "20901" "8083" "10";
assert checkApp "macc" "macc" "20900" "8787" "12";
assert checkApp "mine-platform" "mine-platform" "20903" "8088" "13";
assert checkGuest "mail" "9" false;
assert checkGuest "git-ct" "10" true;
assert checkGuest "files-ct" "11" true;
assert checkGuest "vaultwarden-ct" "16" false;
assert checkGuest "registry-ct" "17" true;
assert checkGuest "matrix-ct" "19" true;
assert c.networking.firewall.interfaces.br-comments.allowedTCPPorts == [ 5432 ];
assert pkgs.lib.hasInfix "host gif gif 172.30.10.2/32 scram-sha-256\nhost comments comments 172.30.11.2/32 scram-sha-256" c.services.postgresql.authentication;
assert builtins.elem "mine-platform-migrate.service" c.systemd.services.docker-mine-platform.requires;
assert rejected "sccl.oci.apps: duplicate repository";
assert rejected "sccl.oci.apps: duplicate port";
assert rejected "sccl.oci.apps: duplicate networkId";
assert rejected "sccl.oci.apps: duplicate bridge";
assert rejected "containers: duplicate scclAddress";
pkgs.runCommand "laeradr-containers" {} "touch $out"
