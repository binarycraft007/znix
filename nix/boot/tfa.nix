{ pkgs
, llvmPackages
, plat ? "qemu"
, tfa ? pkgs.armTrustedFirmwareQemu
}:

let
  aarch64Binutils = pkgs.pkgsCross.aarch64-multiplatform.buildPackages.binutils-unwrapped;
  clangHost = import ../lib/clang-host.nix { inherit pkgs llvmPackages; };
  hostCFlags = clangHost.mkHostCFlags [ pkgs.openssl.dev ];
  hostLdFlags = clangHost.mkHostLdFlags [ pkgs.openssl.out ];
in
pkgs.stdenvNoCC.mkDerivation {
  pname = "tfa-${plat}";
  version = tfa.version;
  src = tfa.src;

  hardeningDisable = [ "all" ];

  nativeBuildInputs = [
    llvmPackages.clang-unwrapped
    llvmPackages.lld
    llvmPackages.llvm
    aarch64Binutils
    pkgs.dtc
    pkgs.openssl
    pkgs.gnumake
    pkgs.coreutils
    pkgs.findutils
  ];

  depsBuildBuild = [
    pkgs.glibc.dev
    pkgs.linuxHeaders
    pkgs.openssl.dev
  ];

  buildPhase = ''
    runHook preBuild

    make -j$NIX_BUILD_CORES \
      PLAT=${plat} \
      CC=clang \
      LD=ld.lld \
      AR=llvm-ar \
      OC=llvm-objcopy \
      OD=llvm-objdump \
      HOSTCC=clang \
      HOSTCCFLAGS="${hostCFlags}" \
      HOSTLDFLAGS="${hostLdFlags}" \
      all bl31

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p "$out"
    find build/${plat} -name 'bl31.elf' -o -name 'bl31.bin' -o -name 'bl1.bin' -o -name 'fip.bin' | while read -r f; do
      cp "$f" "$out/"
    done
    runHook postInstall
  '';

  dontFixup = true;
}
