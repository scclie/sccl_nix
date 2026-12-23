# # sccl_nix

le govno coded

overengineered nixos shit-config for my homelab. 

flakes + home-manager + disko + sops-nix.

![desktop_img](img/niri2.webp)

## ## notes

- repo: [git.sccl.cc/scclie/sccl_nix](https://git.sccl.cc/scclie/sccl_nix),
  mirrored to [codeberg](https://codeberg.org/scclie/sccl_nix)/[github](https://github.com/scclie/sccl_nix)
- `hosts/<name>/` - machine layer: `sccl.{...}`, hardware, disko, packages, profiles
- `nixos/modules/` - system modules layer + `nixos/modules/server/`
- `profiles/` - home-manager layer
- `secrets/` - scopes sops-nix
- `doc/` - infra notes
- `flake.nix` auto-discovers hosts
- all features(modules) are optional for the profiles/hosts, they configured as `sccl.*` in `hosts/.../configuration.nix`


| docs | host | type | role |
|---|---|---|---|
| [doc/hosts/laeradr.md](doc/hosts/laeradr.md); [BIOS](doc/hosts/laeradr-bios.md) | `laeradr` | SFF AM4 server | all my shi... |
| [doc/hosts/sacculos.md](doc/hosts/sacculos.md) | `sacculos` | desktop AM4 PC | main workstation |
| [doc/hosts/aero15laptop.md](doc/hosts/aero15laptop.md) | `aero15laptop` | 15.6" laptop | portable |
| [doc/router.md](doc/router.md) | - | router | routing :D |
| [doc/monitoring.md](doc/monitoring.md) | - | monitroing | metrics&logs sources |

![systemd](https://gif.sccl.cc/api/gif/7jUIClki5yZc-systemd.gif)

## ## inspiration

- `sccl.*` options - [zaneyos](https://gitlab.com/Zaney/zaneyos)
- sops-nix secrets overview that shaped the secrets/ scoping - [lgug2z](https://lgug2z.com/articles/handling-secrets-in-nixos-an-overview/)
- systemd hardening - [notashelf](https://notashelf.dev/posts/insecurities-remedies-i) / [mboelen](https://linux-audit.com/systemd/how-to-harden-a-systemd-service-unit/) / [ryan seipp](https://ryanseipp.com/posts/hardening-nixos)
- native services vs oci - [rui](https://www.ruijiang.me/blog/nixos-oci-containers-pro-tips) / [mrigank](https://mrigank11.github.io/posts/moving-my-homelab-to-nixos)
- docker layers (nixery) - [grahamc](https://grahamc.com/blog/nix-and-layered-docker-images/) / [tazjin](https://tazj.in/blog/nixery-layers)
- nix2container (skipping the tarball bullshit) - [lewo](https://lewo.abesis.fr/posts/nix-build-container-image/)
- socket activation - [vincent bernat](https://vincent.bernat.ch/en/blog/2018-systemd-golang-socket-activation)
- nixos vm tests - [nix.dev](https://nix.dev/tutorials/nixos/build-and-deploy/integration-testing-using-virtual-machines) / [nixcademy](https://nixcademy.com/posts/faster-cheaper-nixos-integration-tests-with-containers)

## ## license

MIT

yoink whatever is useful

use at ur own risk
