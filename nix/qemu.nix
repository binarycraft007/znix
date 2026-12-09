{ pkgs }:

{
  mkQemuSmoke = { board, kernel, initramfs }:
    pkgs.writeShellScriptBin "qemu-smoke" ''
      exec ${pkgs.qemu}/bin/qemu-system-aarch64 \
        -machine ${board.qemuMachine} \
        -cpu ${board.qemuCpu} \
        -m 512M \
        -nographic \
        -no-reboot \
        -kernel ${kernel}/Image \
        -initrd ${initramfs}/initramfs.cpio.gz \
        -append "console=${board.console}" \
        "$@"
    '';

  mkQemuUbootSmoke = { board, uboot, kernel, initramfs, extlinuxConf }:
    let
      bootImg = pkgs.runCommand "uboot-smoke-boot.img" {
        nativeBuildInputs = [ pkgs.dosfstools pkgs.mtools pkgs.util-linux ];
      } ''
        truncate -s 64M "$out"
        sfdisk "$out" <<'EOF'
label: dos
start=2048, type=c, bootable
EOF
        mkfs.vfat -F 32 -n BOOT --offset=2048 "$out"
        mmd -i "$out@@1M" ::/extlinux
        mcopy -i "$out@@1M" ${kernel}/Image ::/Image
        mcopy -i "$out@@1M" ${initramfs}/initramfs.cpio.gz ::/initramfs.cpio.gz
        mcopy -i "$out@@1M" ${extlinuxConf} ::/extlinux/extlinux.conf
      '';
    in
    pkgs.writeShellScriptBin "qemu-uboot-smoke" ''
      TMPIMG=$(mktemp /tmp/znix-uboot-boot.XXXXXX.img)
      trap 'rm -f "$TMPIMG"' EXIT
      cp ${bootImg} "$TMPIMG"
      chmod u+w "$TMPIMG"
      exec ${pkgs.qemu}/bin/qemu-system-aarch64 \
        -machine ${board.qemuMachine} \
        -cpu ${board.qemuCpu} \
        -m 512M \
        -nographic \
        -no-reboot \
        -bios ${uboot}/u-boot.bin \
        -drive if=virtio,format=raw,file="$TMPIMG" \
        "$@"
    '';

  mkQemuDiskSmoke = { board, uboot, diskImage }:
    pkgs.writeShellScriptBin "qemu-disk-smoke" ''
      TMPIMG=$(mktemp /tmp/znix-disk.XXXXXX.img)
      trap 'rm -f "$TMPIMG"' EXIT
      cp "${diskImage}/${board.diskImageName}" "$TMPIMG"
      chmod u+w "$TMPIMG"
      exec ${pkgs.qemu}/bin/qemu-system-aarch64 \
        -machine ${board.qemuMachine} \
        -cpu ${board.qemuCpu} \
        -m 512M \
        -nographic \
        -no-reboot \
        -bios ${uboot}/u-boot.bin \
        -drive if=virtio,format=raw,file="$TMPIMG" \
        "$@"
    '';
}
