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
  nodes.machine = { pkgs, ... }: let
    proxy = name: issuer:
      let
        real = services.${name}.serviceConfig;
        localIssuer = builtins.replaceStrings
          [ "https://id.pierdol.ing/oauth2/openid/${issuer}" ]
          [ "http://127.0.0.1:9090" ];
      in {
        serviceConfig = real // {
          ExecStart = if name == "oauth2-proxy" then localIssuer real.ExecStart
            else pkgs.writeShellScript "macc-proxy-test" (localIssuer services.${name}.script);
          LoadCredential = [
            "client-secret:/fixtures/client"
            "cookie-secret:/fixtures/cookie"
          ];
          Restart = "no";
        };
      };
  in {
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
    users.groups.macc = {};
    users.users.macc = { isSystemUser = true; group = "macc"; };
    users.groups.oauth2-proxy = {};
    users.users.oauth2-proxy = { isSystemUser = true; group = "oauth2-proxy"; };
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
    systemd.services.oauth2-proxy = proxy "oauth2-proxy" "oauth2proxy";
    systemd.services.oauth2-proxy-macc = proxy "oauth2-proxy-macc" "macc";
    environment.etc."oidc/.well-known/openid-configuration".text = builtins.toJSON {
      issuer = "http://127.0.0.1:9090";
      authorization_endpoint = "http://127.0.0.1:9090/authorize";
      token_endpoint = "http://127.0.0.1:9090/token";
      jwks_uri = "http://127.0.0.1:9090/keys";
    };
    systemd.services.issuer.serviceConfig.ExecStart =
      "${pkgs.python3}/bin/python -m http.server 9090 --bind 127.0.0.1 --directory /etc/oidc";
  };
  testScript = ''
    machine.start()
    machine.wait_for_unit("multi-user.target")
    db = "/tank/mon/gatus/db"
    machine.succeed("mkdir -p /tank/mon")
    machine.fail("systemctl start gatus")
    machine.succeed("mount -t tmpfs tmpfs /tank/mon")
    machine.succeed("mkdir -p /tank/mon/gatus /fixtures")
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
    machine.succeed("umask 077; printf fixture >/fixtures/client; printf 0123456789abcdef0123456789abcdef >/fixtures/cookie")
    machine.succeed("systemctl start issuer")
    machine.wait_for_open_port(9090, timeout=30)
    for service, port, domain in [("oauth2-proxy", 4180, "grafana.sccl.cc"), ("oauth2-proxy-macc", 4181, "macc.pierdol.ing")]:
        machine.succeed(f"systemctl start {service}")
        curl = f"curl -sS -H 'Host: {domain}' -H 'X-Forwarded-Proto: https' http://127.0.0.1:{port}"
        machine.wait_until_succeeds(f"{curl}/ping -f", timeout=15)
        machine.succeed(f"{curl}/oauth2/start -D - -o /dev/null | grep -i '^location: http://127.0.0.1:9090/authorize'")
        machine.succeed(f"{curl}/oauth2/callback?error=access_denied -o /dev/null -w '%{{http_code}}' | grep -x 403")
  '';
}
