{ pkgs }:

pkgs.stdenvNoCC.mkDerivation rec {
  pname = "libmodbus";
  version = pkgs.libmodbus.version;
  src = pkgs.libmodbus.src;

  dontConfigure = true;
  dontBuild = true;
  dontFixup = true;

  postPatch = ''
    cat > src/modbus-version.h <<'EOF'
#ifndef MODBUS_VERSION_H
#define MODBUS_VERSION_H
#define LIBMODBUS_VERSION_MAJOR 3
#define LIBMODBUS_VERSION_MINOR 2
#define LIBMODBUS_VERSION_MICRO 0
#define LIBMODBUS_VERSION "3.2.0"
#define LIBMODBUS_VERSION_STRING "3.2.0"
#define LIBMODBUS_VERSION_HEX ((LIBMODBUS_VERSION_MAJOR << 16) | (LIBMODBUS_VERSION_MINOR << 8) | LIBMODBUS_VERSION_MICRO)
#define LIBMODBUS_VERSION_CHECK(major,minor,micro) ( \
    LIBMODBUS_VERSION_MAJOR > (major) || \
    (LIBMODBUS_VERSION_MAJOR == (major) && LIBMODBUS_VERSION_MINOR > (minor)) || \
    (LIBMODBUS_VERSION_MAJOR == (major) && LIBMODBUS_VERSION_MINOR == (minor) && LIBMODBUS_VERSION_MICRO >= (micro)))
#endif
EOF

    cat > src/config.h <<'EOF'
#define HAVE_ARPA_INET_H 1
#define HAVE_BYTESWAP_H 1
#define HAVE_ERRNO_H 1
#define HAVE_FCNTL_H 1
#define HAVE_INTTYPES_H 1
#define HAVE_LIMITS_H 1
#define HAVE_NETDB_H 1
#define HAVE_NETINET_IN_H 1
#define HAVE_NETINET_IP_H 1
#define HAVE_NETINET_TCP_H 1
#define HAVE_STDINT_H 1
#define HAVE_STDLIB_H 1
#define HAVE_STRING_H 1
#define HAVE_STRLCPY 1
#define HAVE_SYS_IOCTL_H 1
#define HAVE_SYS_SOCKET_H 1
#define HAVE_SYS_TIME_H 1
#define HAVE_SYS_TYPES_H 1
#define HAVE_TERMIOS_H 1
#define HAVE_UNISTD_H 1
#define PACKAGE_VERSION "3.2.0"
EOF
  '';

  installPhase = ''
    mkdir -p "$out"
    cp -a . "$out/"
  '';

  meta = {
    description = "Modbus library for Linux (Nix-patched for Zig build)";
    license = pkgs.lib.licenses.lgpl21Plus;
  };
}
