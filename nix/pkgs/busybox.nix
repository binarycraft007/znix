{ pkgs }:

pkgs.pkgsCross.aarch64-multiplatform-musl.busybox.override {
  enableStatic = true;
}
