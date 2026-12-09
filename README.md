# znix

Reproducible embedded Linux firmware build system combining **Nix** (pinned toolchains, kernel, bootloaders, C dependency patching, SquashFS/A-B disk images, CRA SPDX SBOM), **Clang/LLVM** (`LLVM=1` kernel, out-of-tree `.ko` modules, U-Boot, TF-A), **Zig** (`aarch64-linux-musl` static userland & `translate-c`), and **dinit** service supervision for a LoRaWAN § 56 GModG edge gateway.

## Architecture & Invariants

- **Pinned Toolchain:** `nixpkgs` locked in `flake.lock` with `zig 0.17.1`, `llvmPackages_19` (`clang 19.1.7`, `lld`, `llvm`), and `qemu 11.1.2`.
- **Freestanding / Kernel Purity:** Kernel (`nix/kernel.nix`), OOT modules (`nix/modules/`), U-Boot (`nix/boot/uboot.nix`), and TF-A (`nix/boot/tfa.nix`) use `stdenvNoCC` + `clang-unwrapped` + `lld` with `hardeningDisable = [ "all" ]` (no Nix `cc-wrapper` flag injection).
- **Offline Zig + Nix Bridge:** C/C++ dependencies (`zlib`, `libmodbus`, `sx1302_hal`, `dinit`) are fetched and config-patched as pure source trees in `nix/pkgs/*.nix`, symlinked into `deps/<pkg>` by `nix develop`, and compiled by native Zig helpers in `build/*.zig` using `b.path("deps/<pkg>")`. `build.zig.zon` only declares the Zig `translate_c` package (`deps/translate_c`)—never `/nix/store` paths.
- **Target ABI & RootFS:** Static `aarch64-linux-musl` (`ReleaseSmall`), zero `systemd`, zero `glibc`. Read-only `zstd` SquashFS A/B rootfs (`rootfs_a` / `rootfs_b`) with writable `ext4` `/persist` and `tmpfs` `/run` & `/tmp`.
- **Init & Supervision:** `dinit` runs directly as PID 1 (`/sbin/init` → `/bin/dinit`). Its `early-setup` scripted service (`/sbin/boot-setup` from `src/boot_setup.zig`) mounts `/proc`, `/sys`, `/dev`, `/run`, `/tmp`, `/persist`, loads OOT `.ko` modules, and clears A/B trial-boot state before `dinit` starts `/bin/gateway`.

## Repository Layout

```text
├── flake.nix                  # Flake outputs, mkBoard, pinned toolchain, devShell
├── build.zig / build.zig.zon  # Zig build (boot-setup, gateway, dinit, unit tests)
├── build/                     # Native Zig build helpers for deps/ (zlib, libmodbus, sx1302_hal, dinit)
├── etc/dinit.d/               # dinit service units (boot, early-setup, gateway)
├── src/
│   ├── boot_setup.zig         # dinit early-setup oneshot (mounts, OOT insmod, /persist)
│   └── gateway/               # § 56 GModG edge core (lorawan, fieldbus, bacnet, ota)
├── boards/qemu-arm64/         # QEMU virt BSP (defconfigs, extlinux, genimage.cfg)
└── nix/
    ├── lib/clang-host.nix     # Shared unwrapped Clang host/target flags helper
    ├── kernel.nix             # LLVM=1 ARM64 Linux 6.12.121 (out + dev Kbuild)
    ├── modules/               # OOT module builder + smoke_oot.ko
    ├── boot/                  # Clang U-Boot (uboot.nix) & TF-A (tfa.nix)
    ├── pkgs/                  # Pure source + config-patch derivations (zlib, libmodbus, sx1302_hal, dinit, translate_c, busybox)
    ├── image.nix              # depmod merge, rootfs, initramfs, squashfs, genimage A/B disk
    ├── qemu.nix               # QEMU runners (direct kernel, U-Boot, full A/B disk)
    └── sbom.nix               # EU CRA SPDX-2.3 SBOM generator
```

## Common Commands

*(If `nix-command` and `flakes` are not enabled in `/etc/nix/nix.conf`, prefix commands with `NIX_CONFIG="experimental-features = nix-command flakes"`.)*

### Interactive Development
```bash
nix develop
zig build test
zig build -Dtarget=aarch64-linux-musl -Doptimize=ReleaseSmall
```

### Nix Build Targets
Each `nix build` command creates a `./result` symlink to `/nix/store/...` containing the built artifact:
```bash
nix build .#kernel           # -> result/Image, result/dtbs/, result/lib/modules/
nix build .#smokeOotModule   # -> result/lib/modules/<ver>/updates/smoke_oot.ko
nix build .#uboot-qemu       # -> result/u-boot.bin, result/u-boot.elf
nix build .#tfa-qemu         # -> result/bl1.bin, result/bl31.bin, result/bl31.elf
nix build .#rootfs           # -> result/{bin,sbin,etc,lib/modules}/
nix build .#initramfs        # -> result/initramfs.cpio.gz
nix build .#squashfs         # -> result (zstd SquashFS image)
nix build .#disk-image-qemu  # -> result/znix-qemu.img
nix build .#sbom             # -> result/sbom.spdx.json
nix build .#boards.qemu-arm64.diskImage  # -> result/znix-qemu.img
```

Interactive `zig build` installs userland binaries (`sbin/boot-setup`, `bin/gateway`, `bin/dinit`, `bin/dinitctl`, `bin/dinit-check`, `bin/dinit-monitor`, `bin/shutdown`) to `./zig-out/`.

### QEMU Verification Runners
```bash
# Direct kernel + initramfs smoke boot
nix run .#qemu-smoke -- -append "console=ttyAMA0 ZIG_INIT_POWEROFF_TEST=1"

# U-Boot -> Kernel + initramfs boot
nix run .#qemu-uboot-smoke

# Full A/B disk image (U-Boot -> Kernel -> SquashFS + /persist ext4)
nix run .#qemu-disk-smoke
```
