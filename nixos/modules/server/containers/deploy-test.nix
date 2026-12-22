{ pkgs, host }:
let
  real = host.config.systemd.services.sccl-deploy-comments;
  image = "127.0.0.1:5000/comments";
in
assert (real.environment.AUTO_ROLLBACK or "") == "yes";
assert host.config.systemd.services.sccl-deploy-gifs.environment.AUTO_ROLLBACK == "no";
assert host.config.systemd.services.sccl-deploy-mine-platform.environment.AUTO_ROLLBACK == "no";
pkgs.testers.runNixOSTest {
  name = "oci-deploy";
  nodes.machine = { pkgs, ... }: {
    virtualisation.memorySize = 2048;
    virtualisation.docker.enable = true;
    services.dockerRegistry = { enable = true; port = 5000; };
    virtualisation.oci-containers = {
      backend = "docker";
      containers.comments = {
        image = "${image}:main";
        pull = "never";
        autoStart = false;
        ports = [ "127.0.0.1:3000:80" ];
        cmd = [ "/busybox" "httpd" "-f" "-p" "80" "-h" "/" ];
      };
    };
    systemd.services.deploy = {
      inherit (real) path;
      environment = removeAttrs real.environment [ "PATH" ] // {
        IMAGE = image;
        REQUEST = "/run/request";
        HEALTH_TIMEOUT = "6";
      };
      serviceConfig = real.serviceConfig // { Restart = "no"; };
    };
    systemd.services.docker-comments.unitConfig.ConditionPathExists =
      host.config.systemd.services.docker-comments.unitConfig.ConditionPathExists;
    environment.systemPackages = [ pkgs.curl ];
    environment.etc."busybox".source = "${pkgs.pkgsStatic.busybox}/bin/busybox";
  };
  testScript = ''
    machine.wait_for_unit("docker.service")
    machine.wait_until_succeeds("curl -fsS http://127.0.0.1:5000/v2/", timeout=60)
    state = "/var/lib/sccl-deploy-comments/digest"
    machine.succeed("mkdir /image; cp /etc/busybox /image/busybox; echo ok >/image/health")
    def request(tag):
        image = "${image}:" + tag
        machine.succeed(f"tar -C /image -cf - . | docker import - {image}")
        machine.succeed(f"docker push {image}")
        machine.succeed(f"docker inspect --format '{{{{index .RepoDigests 0}}}}' {image} | cut -d@ -f2 >/run/request")
        machine.succeed("grep -Eq '^sha256:[a-f0-9]{64}$' /run/request")

    request("good")
    machine.succeed("systemctl start deploy")
    machine.succeed(f"cmp /run/request {state}", f"cp {state} /run/accepted")
    machine.succeed("systemctl stop docker-comments", "docker rmi ${image}:main")
    machine.succeed("systemctl start deploy", "curl -fsS http://127.0.0.1:3000/health | grep -x ok")
    machine.succeed("mv /image/health /image/broken")
    request("bad")
    machine.fail("systemctl start deploy")
    machine.succeed("cmp /run/request /var/lib/sccl-deploy-comments/failed")
    machine.succeed(f"cmp /run/accepted {state}")
    machine.succeed("curl -fsS http://127.0.0.1:3000/health | grep -x ok")
    running = "docker inspect -f '{{.Id}}' comments"
    restored = machine.succeed(running)
    machine.fail("systemctl start deploy")
    assert machine.succeed(running) == restored
    machine.succeed("echo garbage >/run/request")
    machine.fail("systemctl start deploy")
    machine.succeed(f"cmp /run/accepted {state}")
    machine.succeed("mkdir -p /run/systemd/system/deploy.service.d")
    machine.succeed("printf '[Service]\\nEnvironment=AUTO_ROLLBACK=no MIGRATION=fail-migration.service\\n' >/run/systemd/system/deploy.service.d/manual.conf")
    machine.succeed("printf '[Service]\\nType=oneshot\\nExecStart=/bin/sh -c false\\n' >/run/systemd/system/fail-migration.service")
    machine.succeed("systemctl daemon-reload")
    machine.succeed("echo changed >/image/broken")
    request("manual")
    machine.fail("systemctl start deploy")
    machine.succeed("systemctl is-failed fail-migration")
    machine.fail("systemctl is-active docker-comments")
    machine.succeed("systemctl start docker-comments")
    machine.fail("systemctl is-active docker-comments")
    machine.succeed(f"cmp /run/accepted {state}")
    machine.succeed("cp /run/accepted /run/request")
    machine.fail("systemctl start deploy")
    machine.succeed("sed -i s/false/true/ /run/systemd/system/fail-migration.service", "systemctl daemon-reload")
    machine.succeed("systemctl stop docker-registry")
    machine.succeed("rm /var/lib/sccl-deploy-comments/blocked", "systemctl start deploy")
    machine.succeed("test ! -e /var/lib/sccl-deploy-comments/failed", "curl -fsS http://127.0.0.1:3000/health | grep -x ok")
  '';
}
