{ pkgs }:

let
  # i just wanna cut a few seconds off the end of a video.
  # could probably do that with ffmpeg in one line but i'd have to look up
  # the order in which to put -ss, -i and -to for the 500th fucking time
  # so i figured it'd be easier to just use a gui.
  #
  # anyway here's a whole separate import of nixpkgs so i can use
  # a very specific version of insecure electron to move 2 sliders.
  pkgs' = import pkgs.path {
    inherit (pkgs) system;
    config.permittedInsecurePackages = [ "electron-39.8.10" ];
  };
in
pkgs'.mkShell {
  packages = with pkgs'; [
    ffmpeg
losslesscut
  ];

  shellHook = ''
    echo "video shell - ffmpeg + lossless-cut"
    echo "GUI:  lossless-cut"
    echo "CLI:  ffmpeg"
  '';
}
