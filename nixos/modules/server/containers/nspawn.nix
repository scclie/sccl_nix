{ config, lib, ... }:
let
  addresses = builtins.filter (ip: ip != null)
    (map (guest: guest.scclAddress) (builtins.attrValues config.containers));
in {
  options.containers = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule ({ config, ... }: {
      options.scclAddress = lib.mkOption {
        type = lib.types.nullOr (lib.types.strMatching "10\\.69\\.0\\.([2-9]|[1-9][0-9]|1[0-9][0-9]|2[0-4][0-9]|25[0-4])");
        default = null;
        description = "guest ip on br-svc";
      };
      config = lib.mkIf (config.scclAddress != null) {
        autoStart = true;
        ephemeral = lib.mkDefault true;
        privateNetwork = true;
        hostAddress = "10.69.0.1";
        localAddress = config.scclAddress;
        hostBridge = "br-svc";
      };
    }));
  };
  config.assertions = [{
    assertion = lib.allUnique addresses;
    message = "containers: duplicate scclAddress";
  }];
}
