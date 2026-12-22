{ config, lib, ... }:
let
  blockedCAs = [
    "Comodo AAA Services root"
    "emSign ECC Root CA - G3"
    "emSign Root CA - C1"
    "emSign ECC Root CA - C3"
  ];
in {
  options.containers = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule {
      config = lib.mkIf config.sccl.server.enable {
        config.security.pki = {
          caCertificateBlacklist = blockedCAs;
          useCompatibleBundle = true;
        };
      };
    });
  };

  config = lib.mkIf config.sccl.server.enable {
    security.pki = {
      caCertificateBlacklist = blockedCAs;
      useCompatibleBundle = true;
    };
    services.openssh.settings.KbdInteractiveAuthentication = false;
    assertions = [{
      assertion = lib.versionAtLeast config.boot.kernelPackages.kernel.version "6.18.57";
      message = "requires cve-2026-99999 fix kernel";
    }];

    services.nginx = {
      recommendedProxySettings = true;
      commonHttpConfig = ''
        # nginx >= 1.29.3: retain HSTS even in locations adding Cache-Control.
        add_header_inherit merge;
        add_header Strict-Transport-Security "max-age=86400" always;
        real_ip_header CF-Connecting-IP;
        real_ip_recursive on;
        ${lib.concatMapStringsSep "\n" (range: "set_real_ip_from ${range};") [
          "173.245.48.0/20" "103.21.244.0/22" "103.22.200.0/22"
          "103.31.4.0/22" "141.101.64.0/18" "108.162.192.0/18"
          "190.93.240.0/20" "188.114.96.0/20" "197.234.240.0/22"
          "198.41.128.0/17" "162.158.0.0/15" "104.16.0.0/13"
          "104.24.0.0/14" "172.64.0.0/13" "131.0.72.0/22"
          "2400:cb00::/32" "2606:4700::/32" "2803:f800::/32"
          "2405:b500::/32" "2405:8100::/32" "2a06:98c0::/29"
          "2c0f:f248::/32"
        ]}
      '';
    };
  };
}
