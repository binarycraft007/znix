{ pkgs }:

pkgs.stdenvNoCC.mkDerivation rec {
  pname = "zlib";
  version = pkgs.zlib.version;
  src = pkgs.zlib.src;

  dontConfigure = true;
  dontBuild = true;
  dontFixup = true;

  postPatch = ''
    if [ ! -f zconf.h ] && [ -f zconf.h.in ]; then
      cp zconf.h.in zconf.h
    fi
  '';

  installPhase = ''
    mkdir -p "$out"
    cp -a . "$out/"
  '';

  meta = {
    description = "zlib compression library (Nix-patched for Zig build)";
    license = pkgs.lib.licenses.zlib;
  };
}
