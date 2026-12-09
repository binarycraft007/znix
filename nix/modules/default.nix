{ pkgs, kernel }:

{ pname, version ? "0.1.0", src }:
pkgs.stdenvNoCC.mkDerivation {
  inherit pname version src;

  hardeningDisable = [ "all" ];

  nativeBuildInputs = kernel.moduleBuildDependencies ++ [
    pkgs.gnumake
    pkgs.coreutils
    pkgs.findutils
  ];

  buildPhase = ''
    runHook preBuild
    make -C ${kernel.dev}/lib/modules/${kernel.modDirVersion}/build \
      M=$(pwd) \
      ARCH=${kernel.arch} \
      LLVM=1 \
      LLVM_IAS=1 \
      -j$NIX_BUILD_CORES \
      modules
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out/lib/modules/${kernel.modDirVersion}/extra
    make -C ${kernel.dev}/lib/modules/${kernel.modDirVersion}/build \
      M=$(pwd) \
      ARCH=${kernel.arch} \
      LLVM=1 \
      LLVM_IAS=1 \
      INSTALL_MOD_PATH=$out \
      INSTALL_MOD_STRIP=1 \
      modules_install
    runHook postInstall
  '';

  dontFixup = true;
}
