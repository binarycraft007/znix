{ pkgs
, llvmPackages
, board
, tfa ? null
, uboot ? pkgs.ubootQemuAarch64
, baseDefconfig ? "qemu_arm64_defconfig"
}:

let
  aarch64Binutils = pkgs.pkgsCross.aarch64-multiplatform.buildPackages.binutils-unwrapped;
  clangHost = import ../lib/clang-host.nix { inherit pkgs llvmPackages; };
  targetCC = clangHost.targetCC "aarch64-linux-gnu";
  hostCFlags = clangHost.mkHostCFlags [ pkgs.openssl.dev pkgs.libuuid.dev pkgs.gnutls.dev ];
  hostLdFlags = clangHost.mkHostLdFlags [ pkgs.openssl.out pkgs.libuuid.out pkgs.gnutls.out ];
in
pkgs.stdenvNoCC.mkDerivation {
  pname = "uboot-${board.name}";
  version = uboot.version;
  src = uboot.src;

  hardeningDisable = [ "all" ];

  nativeBuildInputs = [
    llvmPackages.clang-unwrapped
    llvmPackages.lld
    llvmPackages.llvm
    aarch64Binutils
    pkgs.bison
    pkgs.flex
    pkgs.bc
    pkgs.dtc
    pkgs.swig
    pkgs.openssl
    pkgs.libuuid
    pkgs.gnutls
    pkgs.python3
    pkgs.python3Packages.pyelftools
    pkgs.gnumake
    pkgs.coreutils
    pkgs.findutils
    pkgs.gnugrep
    pkgs.gnused
    pkgs.gawk
    pkgs.perl
    pkgs.pkg-config
  ];

  depsBuildBuild = [
    pkgs.glibc.dev
    pkgs.linuxHeaders
    pkgs.openssl.dev
    pkgs.libuuid.dev
    pkgs.gnutls.dev
  ];

  postPatch = ''
    patchShebangs scripts tools
  '';

  configurePhase = ''
    runHook preConfigure

    # Ensure aarch64-linux-gnu-* aliases exist for binutils-unwrapped
    mkdir -p "$TMPDIR/cross-bin"
    for tool in as ld objcopy objdump strip ar nm readelf; do
      if command -v "aarch64-unknown-linux-gnu-$tool" >/dev/null 2>&1; then
        ln -sf "$(command -v "aarch64-unknown-linux-gnu-$tool")" "$TMPDIR/cross-bin/aarch64-linux-gnu-$tool"
      fi
    done
    export PATH="$TMPDIR/cross-bin:$PATH"

    make ${baseDefconfig} \
      HOSTCC=clang \
      HOSTCFLAGS="${hostCFlags}" \
      HOSTLDFLAGS="${hostLdFlags}" \
      CROSS_COMPILE=aarch64-linux-gnu- \
      CC="${targetCC}"

    if [ -f "${board.ubootDefconfig}" ]; then
      KCONFIG_CONFIG=.config scripts/kconfig/merge_config.sh -m .config ${board.ubootDefconfig}
      make olddefconfig \
        HOSTCC=clang \
        HOSTCFLAGS="${hostCFlags}" \
        HOSTLDFLAGS="${hostLdFlags}" \
        CROSS_COMPILE=aarch64-linux-gnu- \
        CC="${targetCC}"
    fi

    runHook postConfigure
  '';

  buildPhase = ''
    runHook preBuild

    export PATH="$TMPDIR/cross-bin:$PATH"
    make -j$NIX_BUILD_CORES \
      HOSTCC=clang \
      HOSTCFLAGS="${hostCFlags}" \
      HOSTLDFLAGS="${hostLdFlags}" \
      CROSS_COMPILE=aarch64-linux-gnu- \
      CC="${targetCC}" \
      ${pkgs.lib.optionalString (tfa != null) "BL31=${tfa}/bl31.elf"}

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p "$out"
    for f in u-boot.bin u-boot.elf u-boot.itb flash.bin SPL; do
      if [ -f "$f" ]; then
        cp "$f" "$out/"
      fi
    done
    cp .config "$out/uboot.config"
    runHook postInstall
  '';

  dontFixup = true;
}
