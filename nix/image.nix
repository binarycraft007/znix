{ pkgs }:

rec {
  mergedModules = { kernel, ootModules ? [] }:
    pkgs.runCommand "merged-modules-${kernel.modDirVersion}" {
      nativeBuildInputs = [ pkgs.kmod pkgs.coreutils ];
    } ''
      mkdir -p $out/lib/modules/${kernel.modDirVersion}
      cp -a ${kernel}/lib/modules/${kernel.modDirVersion}/. $out/lib/modules/${kernel.modDirVersion}/
      chmod -R u+w $out/lib/modules/${kernel.modDirVersion}

      for mod in ${pkgs.lib.concatStringsSep " " ootModules}; do
        if [ -d "$mod/lib/modules/${kernel.modDirVersion}" ]; then
          cp -a "$mod/lib/modules/${kernel.modDirVersion}/." "$out/lib/modules/${kernel.modDirVersion}/"
        fi
      done

      depmod -a -b $out ${kernel.modDirVersion}
    '';

  mkRootfs = { zig, src, mergedModules, patchedDeps ? {} }:
    pkgs.stdenvNoCC.mkDerivation {
      pname = "znix-rootfs";
      version = "0.1.0";
      inherit src;

      nativeBuildInputs = [ zig pkgs.coreutils ];

      postPatch = ''
        mkdir -p deps
        ${pkgs.lib.concatStringsSep "\n" (pkgs.lib.mapAttrsToList (name: dep: ''
          rm -rf "deps/${name}"
          cp -rL "${dep}" "deps/${name}"
          chmod -R u+w "deps/${name}"
        '') patchedDeps)}
      '';

      buildPhase = ''
        runHook preBuild
        export ZIG_GLOBAL_CACHE_DIR="$TMPDIR/zig-global-cache"
        export ZIG_LOCAL_CACHE_DIR="$TMPDIR/zig-local-cache"
        mkdir -p "$ZIG_GLOBAL_CACHE_DIR" "$ZIG_LOCAL_CACHE_DIR"
        zig build --prefix "$out" -Dtarget=aarch64-linux-musl -Doptimize=small
        runHook postBuild
      '';

      installPhase = ''
        runHook preInstall
        mkdir -p "$out"/{bin,sbin,etc/dinit.d,proc,sys,dev,run,tmp,persist,lib/modules}
        if [ -d "${mergedModules}/lib/modules" ]; then
          cp -a "${mergedModules}/lib/modules/." "$out/lib/modules/"
        fi
        if [ -d "${src}/etc/dinit.d" ]; then
          cp -a "${src}/etc/dinit.d/." "$out/etc/dinit.d/"
        fi
        ln -sf /bin/dinit "$out/sbin/init"
        ln -sf /bin/dinit "$out/init"
        runHook postInstall
      '';

      dontFixup = true;
    };

  mkInitramfs = { rootfs }:
    pkgs.runCommand "znix-initramfs" {
      nativeBuildInputs = [ pkgs.cpio pkgs.gzip pkgs.findutils ];
    } ''
      mkdir -p "$out"
      (
        cd "${rootfs}"
        find . -print0 | cpio --null -ov --format=newc --owner=0:0 | gzip -9 > "$out/initramfs.cpio.gz"
      )
    '';

  mkSquashfs = { rootfs }:
    pkgs.runCommand "znix-rootfs.squashfs" {
      nativeBuildInputs = [ pkgs.squashfsTools ];
    } ''
      mksquashfs "${rootfs}" "$out" -noappend -no-exports -all-root -comp zstd
    '';

  mkDiskImage = { board, kernel, squashfs, extlinuxConf }:
    pkgs.runCommand "znix-disk-image-${board.name}" {
      nativeBuildInputs = [
        pkgs.genimage
        pkgs.dosfstools
        pkgs.mtools
        pkgs.e2fsprogs
        pkgs.util-linux
        pkgs.coreutils
      ];
    } ''
      mkdir -p "$out" "$TMPDIR/bootroot/extlinux" "$TMPDIR/input" "$TMPDIR/genimage-tmp"
      cp "${kernel}/Image" "$TMPDIR/bootroot/Image"
      if [ -d "${kernel}/dtbs" ]; then
        cp -a "${kernel}/dtbs" "$TMPDIR/bootroot/dtbs"
      fi
      cp "${extlinuxConf}" "$TMPDIR/bootroot/extlinux/extlinux.conf"
      cp "${squashfs}" "$TMPDIR/input/rootfs.squashfs"

      genimage \
        --rootpath "$TMPDIR/bootroot" \
        --tmppath "$TMPDIR/genimage-tmp" \
        --inputpath "$TMPDIR/input" \
        --outputpath "$out" \
        --config "${board.genimageCfg}"
    '';
}
