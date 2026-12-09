{ pkgs }:

let
  aroSrc = pkgs.fetchzip {
    url = "https://codeberg.org/ziglang/arocc/archive/630d99ed60fe61ccabe721f1af60881f8b2adde3.tar.gz";
    hash = "sha256-lG+T8svTkI3pHJrgTNccZS5sU2pMOMTs2gZ8qbTH5dQ=";
  };
in
pkgs.stdenvNoCC.mkDerivation rec {
  pname = "translate_c";
  version = "2.0.2";

  src = pkgs.fetchzip {
    url = "https://codeberg.org/ziglang/translate-c/archive/zig-0.17.x.tar.gz";
    hash = "sha256-s3kHcl0SEgpTrPsjpzUsQS/6YDCfLCflj/HkIU59Kk0=";
  };

  dontConfigure = true;
  dontBuild = true;
  dontFixup = true;

  postPatch = ''
    mkdir -p deps
    cp -rL ${aroSrc} deps/aro
    chmod -R u+w deps/aro

    cat > build.zig.zon <<'EOF'
.{
    .name = .translate_c,
    .version = "2.0.2",
    .fingerprint = 0x1c84f6455a54f043,
    .minimum_zig_version = "0.17.0",
    .dependencies = .{
        .aro = .{
            .path = "deps/aro",
        },
    },
    .paths = .{
        "build",
        "build.zig",
        "build.zig.zon",
        "deps",
        "src",
        "lib",
        "LICENSE",
        "README.md",
    },
}
EOF
  '';

  installPhase = ''
    mkdir -p "$out"
    cp -a . "$out/"
  '';

  meta = {
    description = "Zig translate-c module with bundled aro C frontend (Nix-patched for offline Zig build)";
    license = pkgs.lib.licenses.mit;
  };
}
