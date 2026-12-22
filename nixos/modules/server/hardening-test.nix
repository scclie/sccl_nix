{ pkgs, host }:
let
  inherit (host.config.systemd) services;
  hardened = name:
    let s = services.${name}.serviceConfig; in
    assert (s.User or "root") != "root";
    assert s.ProtectSystem == "strict" && s.ProtectHome && s.PrivateDevices;
    assert s.NoNewPrivileges && s.CapabilityBoundingSet == "";
    assert builtins.length (s.LoadCredential or []) == (if name == "gatus" then 0 else 2);
    true;
in
assert builtins.all hardened [ "gatus" "oauth2-proxy" "oauth2-proxy-macc" ];
pkgs.testers.runNixOSTest {
  name = "sccl-service-hardening";
  nodes.machine = { pkgs, ... }: {
    environment.systemPackages = [ pkgs.sqlite pkgs.curl ];
    environment.etc."seed-gatus.py".text = ''
      import os, sqlite3
      con = sqlite3.connect("/tank/mon/gatus/db")
      con.execute("pragma journal_mode=wal")
      con.execute("create table sentinel(x)")
      con.execute("insert into sentinel values(42)")
      con.commit()
      os._exit(0)  # leave the last transaction in the wal
    '';
    users.groups.gatus = {};
    users.users.gatus = { isSystemUser = true; group = "gatus"; };
    systemd.services.gatus = {
      inherit (services.gatus) serviceConfig;
      unitConfig = {
        inherit (services.gatus.unitConfig) RequiresMountsFor AssertPathIsMountPoint;
      };
      environment.GATUS_CONFIG_PATH = pkgs.writeText "gatus-test.yaml" ''
        web:
          address: 127.0.0.1
          port: 8080
        storage:
          type: sqlite
          path: /tank/mon/gatus/db
        endpoints:
          - name: self
            url: http://127.0.0.1:8080/health
            interval: 1s
            conditions: ["[STATUS] == 200"]
      '';
    };
  };
  testScript = ''
    machine.start()
    machine.wait_for_unit("multi-user.target")
    db = "/tank/mon/gatus/db"
    machine.succeed("mkdir -p /tank/mon")
    machine.fail("systemctl start gatus")
    machine.succeed("mount -t tmpfs tmpfs /tank/mon")
    machine.succeed("mkdir -p /tank/mon/gatus")
    machine.succeed("${pkgs.python3}/bin/python /etc/seed-gatus.py")
    machine.succeed("systemctl start gatus")
    machine.wait_until_succeeds("curl -fsS http://127.0.0.1:8080/api/v1/endpoints/statuses | grep -q '\"success\":true'", timeout=30)
    machine.succeed("test -s /tank/mon/gatus-before-hardening/db-wal")
    machine.succeed("test -s /tank/mon/gatus-before-hardening/db-shm")
    machine.succeed("cp -r /tank/mon/gatus-before-hardening /restore")
    machine.succeed("sqlite3 /restore/db 'select x from sentinel' | grep -x 42")
    machine.succeed("systemctl restart gatus")
    machine.wait_for_open_port(8080, timeout=30)
    machine.succeed("systemctl stop gatus")
    machine.succeed(f"test $(stat -c %U {db}) = gatus")
    machine.succeed(f"sqlite3 {db} 'select x from sentinel' | grep -x 42")
    machine.succeed(f"sqlite3 {db} 'pragma integrity_check' | grep -x ok")
    machine.succeed(f"sqlite3 {db} '.tables' | grep -v '^sentinel *$'")
    machine.succeed(f"touch {db}-wal {db}-shm")
    machine.succeed("systemctl start gatus")
    machine.wait_for_open_port(8080, timeout=30)
  '';
}
