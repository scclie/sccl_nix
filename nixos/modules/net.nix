{ config, lib, pkgs, ... }:

# fck putin fck putin fck putin fck putin fck putin fck putin fck putin fck putin
# putin fck putin fck putin fck putin fck putin fck putin fck putin fck putin fck
# ...and rkn,
# i fckng need to keep two fckn services on in the system,
# just so that the fucking internet works for me.

lib.mkIf config.sccl.net.enable {
  boot.kernel.sysctl."net.ipv4.ip_default_ttl" = 65;

  networking = {

    networkmanager = {
      enable = true;
      wifi.powersave = false;
      dns = "none";           # mihomo serves DNS on 127.0.0.1:53
    };

    # so let's say some website doesn't load and i wanna check if it's
    # got anything to do with the vpn. how do i do that?
    #
    # `vpn-off`
    #
    # ok now none of the fucking websites load
    #
    # ...oh right. who was listening on 127.0.0.1:53 again?
    nameservers = [ "127.0.0.1" ];

    firewall = {
      enable = true;
      allowedTCPPorts = [ 7890 ];  # mihomo mixed-port for local proxy access
      allowedUDPPorts = [ ];
    };

    hosts = {
      "172.66.165.132" = ["api.zed.dev"];
    };
  };
}
