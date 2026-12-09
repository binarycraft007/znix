{
  name = "qemu-arm64";
  arch = "arm64";
  targetTriple = "aarch64-linux-musl";
  qemuMachine = "virt";
  qemuCpu = "cortex-a53";
  console = "ttyAMA0";
  kernelDefconfig = ./kernel.defconfig;
  ubootDefconfig = ./uboot.defconfig;
  ubootDefconfigBase = "qemu_arm64_defconfig";
  tfaPlat = "qemu";
  extlinuxConf = ./extlinux.conf;
  extlinuxDiskConf = ./extlinux-disk.conf;
  genimageCfg = ./genimage.cfg;
  diskImageName = "znix-qemu.img";
}
