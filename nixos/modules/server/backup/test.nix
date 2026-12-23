{ pkgs, host }:
let
  enabled = host.extendModules {
    modules = [({ lib, ... }: { sccl.backup.resticRepository = lib.mkForce "/repo"; })];
  };
  backup = enabled.config.systemd.services.restic-backup;
in pkgs.testers.runNixOSTest {
  name = "laeradr-backup";
  nodes.machine = { pkgs, ... }: {
    networking.hostId = "00000042";
    networking.useDHCP = false;
    virtualisation.memorySize = 3072;
    virtualisation.emptyDiskImages = [ 1024 ];
    boot.supportedFilesystems = [ "zfs" ];
    boot.zfs.forceImportRoot = false;
    boot.kernelPackages = pkgs.linuxPackages_6_18;
    services.postgresql = { enable = true; package = pkgs.postgresql_16; };
    environment.systemPackages = [ pkgs.restic ];
    systemd.services.restic-backup = {
      inherit (backup) script path serviceConfig;
    };
  };
  testScript = ''
    machine.wait_for_unit("postgresql.service")
    machine.succeed("zpool create -m none tank /dev/vdb", "zfs create -o mountpoint=/tank tank/root",
                    "zfs create -o mountpoint=/var/lib/kanidm tank/kanidm", "zfs create tank/data")
    for name in "db forgejo mail vw matrix minecraft silverbullet macc sftpgo".split():
        machine.succeed(f"zfs create -o mountpoint=/tank/{name} tank/data/{name}")
    machine.succeed("mkdir -p /tank/{gifs,murmur,discord-bridge} /tank/forgejo/{data/repo-archive,repositories} /run/secrets/restic")
    machine.succeed("for k in password s3-access-key s3-secret-key; do echo fixture >/run/secrets/restic/$k; done")
    machine.succeed("echo skip >/tank/sftpgo/private", "echo skip >/tank/forgejo/data/repo-archive/cache",
                    "echo skip >/tank/forgejo/repositories/git", "echo keep >/var/lib/kanidm/identity",
                    "echo keep >/tank/forgejo/data/attachment", "echo keep >/tank/gifs/file")
    sql = "su - postgres -c 'psql -v ON_ERROR_STOP=1 -c \"create database probe\"'"
    machine.succeed(sql, "su - postgres -c 'psql -d probe -c \"create table sentinel as select 42 as n\"'")
    restic = "restic -r /repo -p /run/secrets/restic/password "
    machine.fail("systemctl start restic-backup")
    machine.succeed("test ! -e /repo/config", "test -z \"$(zfs list -Ht snapshot)\"")
    machine.succeed(restic + "init", "systemctl start restic-backup", restic + "check --read-data")
    machine.succeed(restic + "restore latest --target /restore")
    for name in ("identity", "file", "attachment"):
        machine.succeed(f"find /restore -type f -name {name} -exec cat {{}} + | grep -x keep")
    machine.succeed("test -z \"$(find /restore -name sftpgo -o -name repo-archive -o -name repositories)\"")
    machine.succeed("test -z \"$(zfs list -Ht snapshot)\"", "test ! -e /run/restic-backup/postgres.sql")
    # a different bootstrap role lets pg_dumpall create postgres without ignoring errors
    machine.succeed("install -d -o postgres -m 0700 /run/recovery")
    machine.succeed("runuser -u postgres -- initdb -D /run/recovery/db -U recovery --auth-local=trust")
    machine.succeed("runuser -u postgres -- pg_ctl -D /run/recovery/db -l /run/recovery/log -o '-k /run/recovery -c listen_addresses=' -w start")
    psql = "psql -X -v ON_ERROR_STOP=1 -h /run/recovery -U recovery"
    machine.succeed(f"{psql} -d postgres </restore/run/restic-backup/postgres.sql")
    machine.succeed(f"{psql} -At -d probe -c 'select n from sentinel' | grep -x 42")
  '';
}
