{ pkgs }:

pkgs.stdenvNoCC.mkDerivation rec {
  pname = "dinit";
  version = pkgs.dinit.version;
  src = pkgs.dinit.src;

  dontConfigure = true;
  dontBuild = true;
  dontFixup = true;

  installPhase = ''
    mkdir -p "$out"
    cp -a . "$out/"
  '';

  meta = {
    description = "dinit service manager and init system (Nix-fetched source for Zig build)";
    license = pkgs.lib.licenses.asl20;
  };
}
