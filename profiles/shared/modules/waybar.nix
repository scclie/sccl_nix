{ config, pkgs, ... }:

{
  stylix.targets.waybar.enable = false;

  programs.waybar = {
    enable = true;

    settings = {
      mainBar = {
        layer = "top";
        position = "top";
        height = 34; # not too thicc, not too thin
        spacing = 0;

        modules-left = [ "niri/workspaces" "niri/window" ];
        modules-center = [ "clock" ];
        modules-right = [
          "niri/language"
          "wireplumber"
          "network"
          "cpu"
          "memory"
          "temperature"
          "battery"
          "tray"
        ];

        "niri/workspaces" = {
          format = "{index}";
          on-click = "activate";
        };

        "niri/window" = {
          format = "{}";
          max-length = 50;
          separate-outputs = true;
        };

        "niri/language" = {
          format = "finger cult: {long}";
          min-length = 5;
          tooltip = true;
        };

        clock = {
          interval = 1;
          format = "{:%H:%M:%S\n%d.%m.%y}";
          format-alt = "{:%H:%M:%S %A, %d %B %Y}";
          tooltip-format = "<tt><small>{calendar}</small></tt>";
          calendar = {
            mode = "month";
            mode-mon-col = 3;
            weeks-pos = "right";
            on-scroll = 1;
            format = {
              months = "<span color='#88c0d0'><b>{}</b></span>";
              days = "<span color='#d8dee9'><b>{}</b></span>";
              weeks = "<span color='#81a1c1'><b>W{}</b></span>";
              weekdays = "<span color='#8fbcbb'><b>{}</b></span>";
              today = "<span color='#bf616a'><b><u>{}</u></b></span>";
            };
          };
        };

        cpu = {
          interval = 2;
          format = "goblin activity: {usage}%";
          tooltip = true;
          min-length = 5;
        };

        memory = {
          interval = 2;
          format = "slop pile: {used:0.1f}G";
          tooltip-format = "RAM: {used:0.1f}G / {total:0.1f}G";
          min-length = 5;
        };

        temperature = {
          interval = 2;
          # whose fucking temperature is this btw
          #
          # `cat /sys/class/hwmon/hwmon2/{name,temp1_label}` says amdgpu, edge
          # on sacculos. cool. what does it say on the laptop?
          # for that matter what's it gonna say on sacculos next boot?
          #
          # mb just leave it at "tea" for now
          hwmon-path = "/sys/class/hwmon/hwmon2/temp1_input";
          critical-threshold = 80;
          format = "tea: {temperatureC}°";
          tooltip = true;
        };

        battery = {
          interval = 10;
          states = {
            warning = 30;
            critical = 15;
          };
          format = "survival probability: {capacity}%";
          format-charging = " {capacity}%";
          format-plugged = " {capacity}%";
          tooltip-format = "{timeTo}\n{power}W";
        };

        network = {
          interval = 2;
          format-wifi = "alien contact: {signalStrength}%"; # 
          format-ethernet = "fbi endpoint: {ipaddr}"; # 󰩟
          format-disconnected = "disconnected"; # 
          tooltip-format = "{essid}\n{ipaddr}/{cidr}\n {bandwidthDownBits}  {bandwidthUpBits}";
          on-click = "nmtui";
        };

        wireplumber = {
          scroll-step = 2.5;
          format = "auditory violence: {volume}%";
          format-muted = " muted";
          on-click = "pavucontrol";
          tooltip-format = "{node_name}\n{volume}%";
          min-length = 5;
        };

        tray = {
          icon-size = 14;
          spacing = 14;
        };
      };
    };

    style = ''
      * {
        font-family: "CaskaydiaCove Nerd Font", sans-serif;
        font-size: 13px;
        border: none;
        border-radius: 0;
        min-height: 0;
      }

      window#waybar {
        background: #242933;
        color: #effff4;
      }

      window#waybar > box {
        background: transparent;
        margin: 0;
        padding: 0;
      }

      #workspaces {
        background: transparent;
        margin: 0 8px 0 0;
        padding: 0;
      }

      #workspaces button {
        padding: 0 8px;
        background: transparent;
        color: #d8dee9;
        margin: 0 2px 0 0;
        transition: none;
        box-shadow: none;
        border-bottom: 2px solid transparent;
      }

      #workspaces button:hover {
        background: #4c566a;
      }

      #workspaces button.active {
        color: #2e3440;
        box-shadow: none;
        border-bottom: 2px solid transparent;
      }

      #workspaces button:nth-child(1) { color: #bf616a; font-weight: 700; background: #2e3440; }
      #workspaces button:nth-child(1).active { background: #bf616a; color: #2e3440; }

      #workspaces button:nth-child(2) { color: #d08770; font-weight: 700; background: #2e3440; }
      #workspaces button:nth-child(2).active { background: #d08770; color: #2e3440; }

      #workspaces button:nth-child(3) { color: #ebcb8b; font-weight: 700; background: #2e3440; }
      #workspaces button:nth-child(3).active { background: #ebcb8b; color: #2e3440; }

      #workspaces button:nth-child(4) { color: #a3be8c; font-weight: 700; background: #2e3440; }
      #workspaces button:nth-child(4).active { background: #a3be8c; color: #2e3440; }

      #workspaces button:nth-child(5) { color: #8fbcbb; font-weight: 700; background: #2e3440; }
      #workspaces button:nth-child(5).active { background: #8fbcbb; color: #2e3440; }

      #workspaces button:nth-child(6) { color: #88c0d0; font-weight: 700; background: #2e3440; }
      #workspaces button:nth-child(6).active { background: #88c0d0; color: #2e3440; }

      #workspaces button:nth-child(7) { color: #81a1c1; font-weight: 700; background: #2e3440; }
      #workspaces button:nth-child(7).active { background: #81a1c1; color: #2e3440; }

      #workspaces button:nth-child(8) { color: #5e81ac; font-weight: 700; background: #2e3440; }
      #workspaces button:nth-child(8).active { background: #5e81ac; color: #2e3440; }

      #workspaces button:nth-child(9) { color: #b48ead; font-weight: 700; background: #2e3440; }
      #workspaces button:nth-child(9).active { background: #b48ead; color: #2e3440; }

      #workspaces button:nth-child(10) { color: #d8dee9; font-weight: 700; background: #2e3440; }
      #workspaces button:nth-child(10).active { background: #d8dee9; color: #2e3440; }

      #workspaces button.urgent {
        background: #bf616a;
        color: #eceff4;
        font-weight: 700;
      }

      #window {
        margin: 0;
        padding: 0;
        color: #88c0d0;
        font-weight: 500;
        background: none;
      }

      #clock {
        margin: 0;
        padding: 0 16px;
        background: #81a1c1;
        color: #2e3440;
        font-weight: 700;
      }

      #language,
      #wireplumber,
      #network,
      #cpu,
      #memory,
      #temperature,
      #battery,
      #tray {
        margin: 0 2px 0 0;
        padding: 0 4px;
        background: #2e3440;
        color: #eceff4;
      }

      #language {
        color: #8fbcbb;
      }

      #wireplumber {
        color: #88c0d0;
      }

      #network {
        color: #a3be8c;
      }

      #cpu {
        color: #ebcb8b;
      }

      #memory {
        color: #d08770;
      }

      #temperature {
        color: #bf616a;
      }

      #battery {
        color: #a3be8c;
      }

      #temperature.critical {
        background: #bf616a;
        color: #eceff4;
      }

      #battery.warning {
        color: #ebcb8b;
      }

      #battery.critical {
        color: #bf616a;
      }

      #battery.charging {
        color: #8fbcbb;
      }

      #idle_inhibitor.activated {
        color: #ebcb8b;
      }

      #tray {
        margin-right: 0;
        padding: 0 6 0 6px;
      }

      tooltip {
        background: rgb(46, 52, 64);
        border: 1px solid #81a1c1;
        color: #eceff4;
      }

      tooltip label {
        color: #eceff4;
      }
    '';
  };
}
