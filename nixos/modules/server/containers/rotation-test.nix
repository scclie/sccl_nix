{ pkgs, host }:
let
  c = host.config;
  apps = c.sccl.oci.apps;
  check = name: app:
    let
      env = c.sops.templates."${app.repository}-env";
      service = c.systemd.services."docker-${name}";
    in
    assert env.restartUnits == [ "docker-${name}.service" ];
    assert c.virtualisation.oci-containers.containers.${name}.environmentFiles == [ env.path ];
    assert app.database == null || (
      builtins.elem "${name}-db.service" service.after &&
      builtins.elem "${name}-db.service" service.requires
    );
    true;
  dbService = name:
    let real = c.systemd.services."${name}-db"; in {
      inherit (real) script after requires;
      serviceConfig = real.serviceConfig // {
        LoadCredential = [ "db-password:/run/${name}-password" ];
      };
    };
in
assert builtins.all (name: check name apps.${name}) (builtins.attrNames apps);
assert c.sops.secrets."gif-sccl/db-password".restartUnits == [ "gifs-db.service" ];
assert c.sops.secrets."comments/db-password".restartUnits == [ "comments-db.service" ];
assert c.sops.secrets."mine-platform/db-password".restartUnits == [ "mine-platform-db.service" ];
pkgs.testers.runNixOSTest {
  name = "sccl-oci-rotation";
  nodes.machine = { lib, ... }: {
    services.postgresql = {
      enable = true;
      package = c.services.postgresql.package;
      enableTCPIP = true;
      authentication = lib.mkBefore "host all all 127.0.0.1/32 scram-sha-256";
    };
    systemd.services = {
      gifs-db = dbService "gifs";
      comments-db = dbService "comments";
      mine-platform-db = dbService "mine-platform";
    };
  };
  testScript = ''
    machine.wait_for_unit("postgresql.service")
    for service, role in [("gifs", "gif"), ("comments", "comments"), ("mine-platform", "mine_platform")]:
        path = f"/run/{service}-password"
        login = f"psql -w -h 127.0.0.1 -U {role} -d {role}"
        machine.succeed(f"umask 077; printf old-pass >{path}")
        machine.succeed(f"systemctl start {service}-db")
        machine.succeed(f"PGPASSWORD=old-pass {login} -c 'create table sentinel(x int)'")
        machine.succeed(f"printf new-pass >{path}")
        machine.succeed(f"systemctl restart {service}-db")
        machine.fail(f"PGPASSWORD=old-pass {login} -c 'select 1'")
        machine.succeed(f"PGPASSWORD=new-pass {login} -c 'select * from sentinel'")
        machine.succeed(f"truncate -s0 {path}")
        machine.fail(f"systemctl restart {service}-db")
        machine.succeed(f"PGPASSWORD=new-pass {login} -c 'select 1'")
  '';
}
