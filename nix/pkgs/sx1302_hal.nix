{ pkgs }:

pkgs.stdenvNoCC.mkDerivation rec {
  pname = "sx1302_hal";
  version = "2.1.0";

  src = pkgs.fetchFromGitHub {
    owner = "Lora-net";
    repo = "sx1302_hal";
    rev = "V${version}";
    hash = "sha256-coea5Pzsm66+HrTqDVCan0O+n0pBV2RhxCER0aofWgc=";
  };

  dontConfigure = true;
  dontBuild = true;
  dontFixup = true;

  postPatch = ''
    cat > libloragw/inc/config.h <<'EOF'
#ifndef _LORAGW_CONFIGURATION_H
#define _LORAGW_CONFIGURATION_H
#define LIBLORAGW_VERSION "2.1.0"
#define DEBUG_AUX 0
#define DEBUG_COM 0
#define DEBUG_MCU 0
#define DEBUG_I2C 0
#define DEBUG_REG 0
#define DEBUG_HAL 0
#define DEBUG_LBT 0
#define DEBUG_GPS 0
#define DEBUG_RAD 0
#define DEBUG_CAL 0
#define DEBUG_SX1302 0
#define DEBUG_FTIME 0
#endif
EOF
  '';

  installPhase = ''
    mkdir -p "$out"
    cp -a . "$out/"
  '';

  meta = {
    description = "Semtech SX1302/SX1303 LoRaWAN concentrator HAL (Nix-patched for Zig build)";
    license = pkgs.lib.licenses.bsd3;
  };
}
