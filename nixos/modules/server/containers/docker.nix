{ config, lib, pkgs, ... }:
{
  config = lib.mkIf config.sccl.server.enable {
    virtualisation.oci-containers.backend = "docker";
    virtualisation.docker = {
      enable = true;
      package = pkgs.callPackage ../docker-package.nix {};
      storageDriver = "zfs";
      autoPrune.enable = true;
      daemon.settings = {
        log-driver = "json-file";
        log-opts = { max-size = "10m"; max-file = "3"; };
        insecure-registries = [ "10.69.0.17:5000" ];
      };
    };
  };
}
