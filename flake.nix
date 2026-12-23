{
  description = "sacculos NixOS configuration";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.05"; # stable packages frfr

    # takes fucking forever for packages to get updated on stable...
    # come to think of it, takes fucking forever on unstable too
    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";

    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs";

    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    stylix.url = "github:danth/stylix/release-26.05";
    chaotic.url = "github:chaotic-cx/nyx/nyxpkgs-unstable";

    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";

    forgesync.url = "github:lukaswrz/forgesync";
    forgesync.inputs.nixpkgs.follows = "nixpkgs";
  };

outputs = { self, nixpkgs, nixpkgs-unstable, disko, home-manager, stylix, chaotic, forgesync, ... }@inputs:
let
  system = "x86_64-linux";

  # btw if the package works on the host but refuses to eval in `nix develop`
  # bc it's unfree, and you're about to go check whether u set allowUnfree
  # in nixos/modules/nix.nix... u did. i checked. wrong fucking pkgs.
  # the shells get this one.
  pkgs = import nixpkgs {
    inherit system;
  };

  pkgs-unstable = import nixpkgs-unstable {
    inherit system;
  };

  # host builder go brrr
  mkHost = hostName: nixpkgs.lib.nixosSystem {
    inherit system;

    specialArgs = {
      inherit inputs pkgs-unstable;
      # apparently using a non-standard keyboard layout wasn't enough of a pain
      # in the ass so i got myself a non-standard fucking keyboard as well.
      #
      # the laptop keyboard needs colemak_dh,rulemak. the sofle already does
      # colemak-dh via vial so it needs us,rulemak_vial. fair enough.
      #
      # now what the fuck happens when i plug the sofle into the laptop
      #
      # last time i checked the hostname doesn't change when i do that...
      # so now i have to fuck around with two different sets of layouts
      # on the same damn laptop just to type the exact same way on both keyboards.
      scclKbLayout = if hostName == "aero15laptop"
        then "colemak_dh,rulemak"
        else "us,rulemak_vial";
      scclKbOptions = if hostName == "aero15laptop"
        then "caps:backspace,grp:win_space_toggle,lv3:ralt_alt"
        else "caps:backspace,grp:win_space_toggle,lv3:ralt_alt";
      scclKbVariant = if hostName == "aero15laptop" then "colemak" else "vial";
      scclKbExtraRules = "";
    };

    modules = [
      ./nixos/modules/core.nix
      ./hosts/${hostName}/configuration.nix
      (if builtins.pathExists ./hosts/${hostName}/disko.nix
       then ./hosts/${hostName}/disko.nix
       else {})
      disko.nixosModules.disko
    ];
  };

  # before you start fucking around with this function:
  #
  #   ls hosts/whatever/configuration.nix
  #   hosts/whatever/configuration.nix
  #
  # cool. now do `git ls-files hosts/whatever/configuration.nix`
  #
  # ...
  #
  # yeah.
  #
  # `./hosts` here is in the copy of the flake nix put in /nix/store.
  # git add the damn file. you don't even have to commit it.
  isValidHost = name: type:
    type == "directory" &&
    builtins.pathExists (./hosts + "/${name}/configuration.nix");

  hostEntries = builtins.readDir ./hosts;
  validHosts = builtins.filter
    (name: isValidHost name hostEntries.${name})
    (builtins.attrNames hostEntries);

  # attrset -> list of names -> list of attrsets -> attrset
  # i wanted to avoid having to type out the names of all 3 of my computers.
  hostsAttrSet = builtins.listToAttrs (
    map (name: {
      name = name;
      value = mkHost name;
    }) validHosts
  );

  # ...and both of my shells.
  # shells/video.nix -> nix develop .#video
  # `nix develop` on its own will look for `default`, so if i ever figure out
  # what the fuck i usually develop i can just drop a default.nix in there.
  shellEntries = builtins.readDir ./shells;
  validShells = builtins.filter
    (name: shellEntries.${name} == "regular" && builtins.match ".*\\.nix" name != null)
    (builtins.attrNames shellEntries);

  shellAttrSet = builtins.listToAttrs (
    map (name: {
      name = builtins.elemAt (builtins.match "(.*)\\.nix" name) 0;
      value = import (./shells + "/${name}") { inherit pkgs; };
    }) validShells
  );
in {
  nixosConfigurations = hostsAttrSet;

  packages.${system} = {
    prompp = pkgs.callPackage ./nixos/modules/server/monitoring/prompp.nix {};
    monitoring-dashboards = pkgs.callPackage ./nixos/modules/server/monitoring/dashboards {
      security = true;
      hardware = true;
    };
  };

  # some of these boot actual vms btw. unless they're cached, in which case
  # congratulations, the vm you booted last thursday is still working last thursday.
  #
  # i mean i could just push a broken image to prod to see if it rolls back
  # but then how the fuck do i roll it back if the part that rolls it back
  # is the part i'm trying to figure out whether i fucked up or not
  checks.${system} = import ./nixos/modules/server/monitoring/checks.nix {
    inherit pkgs;
    prompp = self.packages.${system}.prompp;
  } // {
    backup = import ./nixos/modules/server/backup/test.nix {
      inherit pkgs;
      host = hostsAttrSet.laeradr;
    };
    oci-deploy = import ./nixos/modules/server/containers/deploy-test.nix {
      inherit pkgs;
      host = hostsAttrSet.laeradr;
    };
    oci-rotation = import ./nixos/modules/server/containers/rotation-test.nix {
      inherit pkgs;
      host = hostsAttrSet.laeradr;
    };
    service-hardening = import ./nixos/modules/server/hardening-test.nix {
      inherit pkgs;
      host = hostsAttrSet.laeradr;
    };
    containers = import ./nixos/modules/server/containers/checks.nix {
      inherit pkgs;
      host = hostsAttrSet.laeradr;
    };
  };

  devShells.${system} = shellAttrSet;
};
}
