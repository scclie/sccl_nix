{ config, lib, pkgs, ... }:
let
  cfg = config.sccl.monitoring;
  fw = config.networking.firewall;
  uplink = config.networking.nat.externalInterface;
  interfaces = [ uplink "wg0" ];
  # Count the physical leg once, including forwarded container and VPN traffic.
  traffic = direction: hook: iface: peer: ''
    chain ${direction} {
      type filter hook ${hook} priority -120; policy accept;
      ${iface}name != "${uplink}" return
      ip ${peer} != { 0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 127.0.0.0/8, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16, 224.0.0.0/3 } goto ${direction}_external
      ip6 ${peer} 2000::/3 goto ${direction}_external
      counter comment "bytes ${uplink} ${direction} local"
    }
    chain ${direction}_external {
      counter comment "bytes ${uplink} ${direction} external"
    }
  '';
  names = {
    "22" = "ssh"; "25" = "smtp"; "53" = "dns"; "80" = "http"; "443" = "https";
    "465" = "smtps"; "587" = "submission"; "993" = "imaps"; "7881" = "livekit";
    "8081" = "sftpgo"; "8082" = "sftpgo"; "8448" = "matrix"; "25565" = "minecraft";
    "24454" = "voice"; "64738" = "mumble"; "50100-50200" = "livekit";
    ${toString config.sccl.wireguard.port} = "wireguard";
    other = "other";
  };
  ports = proto:
    let prefix = "allowed${lib.toUpper proto}Port";
    in map toString fw."${prefix}s"
      ++ map (r: "${toString r.from}-${toString r.to}") fw."${prefix}Ranges";
  chains = lib.cartesianProduct { device = interfaces; proto = [ "tcp" "udp" ]; };
  chainName = c: "${c.device}_${c.proto}";
  rules = pkgs.writeText "sccl-monitor.nft" ''
    destroy table inet sccl_monitor
    table inet sccl_monitor {
      ${traffic "receive" "prerouting" "iif" "saddr"}
      ${traffic "transmit" "postrouting" "oif" "daddr"}
      ${lib.concatMapStringsSep "\n" (c: ''
        chain ${chainName c} {
          ${lib.concatMapStringsSep "\n" (port:
            lib.optionalString (port != "other") "${c.proto} dport ${port} "
            + ''counter return comment "${c.device} ${c.proto} ${port} ${names.${port} or "custom"}"''
          ) (ports c.proto ++ [ "other" ])}
        }
      '') chains}
      chain ingress {
        type filter hook prerouting priority -110; policy accept;
        ct direction reply return
        fib daddr type != local return
        ${lib.concatMapStringsSep "\n" (c: let
          match = if c.proto == "tcp" then "tcp flags & (syn | ack) == syn" else "meta l4proto udp";
        in ''iifname "${c.device}" ${match} goto ${chainName c}'') chains}
      }
    }
  '';
  dir = "/run/sccl-monitor";
  sandbox = {
    CapabilityBoundingSet = [ "CAP_NET_ADMIN" ];
    NoNewPrivileges = true;
    ProtectSystem = "strict";
    ProtectHome = true;
    PrivateTmp = true;
  };
in {
  options.sccl.monitoring.security.enable = lib.mkEnableOption "ingress, authentication and WireGuard monitoring";

  config = lib.mkIf cfg.security.enable {
    assertions = [{
      assertion = cfg.enable && config.services.nginx.enable && config.sccl.wireguard.enable
        && config.networking.nat.externalInterface != null;
      message = "Security monitoring requires monitoring, nginx, WireGuard and a NAT uplink";
    }];

    services.nginx.additionalModules = [ pkgs.nginxModules.vts ];
    services.prometheus.scrapeConfigs = [{
      job_name = "nginx-vhosts";
      static_configs = [{ targets = [ "127.0.0.1:9145" ]; }];
      metric_relabel_configs = [
        { source_labels = [ "__name__" ]; regex = "nginx_vts_server_(requests|bytes)_total"; action = "keep"; }
        { source_labels = [ "host" ]; regex = "\\*"; action = "drop"; }
      ];
    }];

    # Use configured server names, never arbitrary client Host headers.
    services.nginx.commonHttpConfig = ''
      vhost_traffic_status_zone;
      vhost_traffic_status_filter_by_host off;
      server {
        listen 127.0.0.1:9145;
        server_name localhost;
        access_log off;
        vhost_traffic_status_bypass_stats on;
        location = /metrics {
          vhost_traffic_status_display;
          vhost_traffic_status_display_format prometheus;
        }
        location / { return 404; }
      }

      map $request_uri $sccl_probe {
        default 0;
        ~*^[^?]*/[.]env([./?]|$) env;
        ~*^[^?]*/[.]git(/|[?]|$) git;
        ~*^[^?]*/(wp-login[.]php|wp-admin|xmlrpc[.]php)(/|[?]|$) wordpress;
      }
      log_format sccl_probe 'sccl_probe=$sccl_probe';
      access_log /var/log/nginx/access.log combined;
      access_log syslog:server=unix:/dev/log,tag=sccl_probe,nohostname sccl_probe if=$sccl_probe;
    '';

    # don't fuck with iptables
    systemd.services.sccl-ingress = {
      wantedBy = [ "multi-user.target" ];
      serviceConfig = sandbox // {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${pkgs.nftables}/bin/nft -f ${rules}";
        ExecStop = "${pkgs.nftables}/bin/nft destroy table inet sccl_monitor";
      };
    };
    systemd.services.sccl-security-metrics = {
      requires = [ "sccl-ingress.service" ];
      after = [ "sccl-ingress.service" "wireguard-wg0.service" ];
      path = [ pkgs.nftables pkgs.wireguard-tools pkgs.jq ];
      serviceConfig = sandbox // {
        Type = "oneshot";
        ReadWritePaths = [ dir ];
      };
      script = ''
        set -euo pipefail
        wg show wg0 latest-handshakes > "$TMPDIR/peers"
        nft -j list table inet sccl_monitor |
          jq -er --argjson timestamp "$(date +%s)" --rawfile peers "$TMPDIR/peers" \
            -f ${./security.jq} > ${dir}/security.tmp
        mv ${dir}/security.tmp ${dir}/security.prom
      '';
      environment.TMPDIR = "/tmp";
    };
    systemd.timers.sccl-security-metrics = {
      wantedBy = [ "timers.target" ];
      timerConfig = { OnBootSec = "15s"; OnUnitActiveSec = "15s"; AccuracySec = "1s"; };
    };
  };
}
