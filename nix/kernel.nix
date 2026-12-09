{ pkgs
, llvmPackages
, board
, linux ? pkgs.linux_6_12
}:

let
  arch = board.arch or "arm64";
  modDirVersion = linux.modDirVersion;
  moduleBuildDependencies = [
    llvmPackages.clang-unwrapped
    llvmPackages.lld
    llvmPackages.llvm
    pkgs.bc
    pkgs.bison
    pkgs.flex
    pkgs.perl
    pkgs.python3
    pkgs.openssl
    pkgs.elfutils
    pkgs.pahole
    pkgs.kmod
    pkgs.cpio
    pkgs.zstd
  ];

  clangHost = import ./lib/clang-host.nix { inherit pkgs llvmPackages; };
  hostCFlags = clangHost.mkHostCFlags [ pkgs.openssl.dev pkgs.elfutils.dev ];
  hostLdFlags = clangHost.mkHostLdFlags [ pkgs.openssl.out pkgs.elfutils.out ];
in
pkgs.stdenvNoCC.mkDerivation {
  pname = "linux-clang";
  version = linux.version;
  src = linux.src;

  outputs = [ "out" "dev" ];
  hardeningDisable = [ "all" ];

  nativeBuildInputs = moduleBuildDependencies ++ [
    pkgs.gnumake
    pkgs.gnugrep
    pkgs.gnused
    pkgs.gawk
    pkgs.coreutils
    pkgs.findutils
    pkgs.xz
    pkgs.gzip
    pkgs.pkg-config
  ];

  depsBuildBuild = [
    pkgs.glibc.dev
    pkgs.linuxHeaders
    pkgs.openssl.dev
    pkgs.elfutils.dev
  ];

  makeFlags = [
    "ARCH=${arch}"
    "LLVM=1"
    "LLVM_IAS=1"
    "HOSTCC=clang"
    "HOSTCXX=clang++"
  ];

  configurePhase = ''
    runHook preConfigure

    cp ${board.kernelDefconfig} .config
    chmod u+w .config

    make $makeFlags \
      HOSTCFLAGS="${hostCFlags}" \
      HOSTLDFLAGS="${hostLdFlags}" \
      olddefconfig

    runHook postConfigure
  '';

  buildPhase = ''
    runHook preBuild

    make $makeFlags -j$NIX_BUILD_CORES \
      HOSTCFLAGS="${hostCFlags}" \
      HOSTLDFLAGS="${hostLdFlags}" \
      Image dtbs modules

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p $out/dtbs
    cp arch/${arch}/boot/Image $out/Image
    if [ -d arch/${arch}/boot/dts ]; then
      find arch/${arch}/boot/dts -name '*.dtb' -exec cp --parents {} $out/dtbs/ \;
    fi

    make $makeFlags \
      HOSTCFLAGS="${hostCFlags}" \
      HOSTLDFLAGS="${hostLdFlags}" \
      INSTALL_MOD_PATH=$out \
      INSTALL_MOD_STRIP=1 \
      modules_install

    local kbuild="$dev/lib/modules/${modDirVersion}/build"
    mkdir -p "$kbuild"
    cp .config Makefile Module.symvers "$kbuild/"
    cp -a include scripts tools "$kbuild/"
    mkdir -p "$kbuild/arch/${arch}"
    cp -a arch/${arch}/include arch/${arch}/Makefile "$kbuild/arch/${arch}/"
    if [ -f arch/${arch}/kernel/module.lds ]; then
      mkdir -p "$kbuild/arch/${arch}/kernel"
      cp arch/${arch}/kernel/module.lds "$kbuild/arch/${arch}/kernel/"
    fi
    if [ -f scripts/module.lds ]; then
      cp scripts/module.lds "$kbuild/scripts/"
    fi

    # Replace build/source symlinks in $out/lib/modules with clean pointers to $dev
    rm -f $out/lib/modules/${modDirVersion}/build $out/lib/modules/${modDirVersion}/source
    ln -s "$kbuild" $out/lib/modules/${modDirVersion}/build

    runHook postInstall
  '';

  dontFixup = true;

  passthru = {
    inherit arch modDirVersion moduleBuildDependencies;
    llvm = llvmPackages;
  };
}
