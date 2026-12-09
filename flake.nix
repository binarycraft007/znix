{
  description = "Nix + Zig + Clang Embedded Linux Firmware (LoRaWAN § 56 GModG Gateway)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };
      llvmPackages = pkgs.llvmPackages_19;
      zig = pkgs.zig;

      patchedDeps = {
        zlib = import ./nix/pkgs/zlib.nix { inherit pkgs; };
        libmodbus = import ./nix/pkgs/libmodbus.nix { inherit pkgs; };
        sx1302_hal = import ./nix/pkgs/sx1302_hal.nix { inherit pkgs; };
        translate_c = import ./nix/pkgs/translate_c.nix { inherit pkgs; };
        dinit = import ./nix/pkgs/dinit.nix { inherit pkgs; };
      };
      busybox = import ./nix/pkgs/busybox.nix { inherit pkgs; };

      imageLib = import ./nix/image.nix { inherit pkgs; };
      qemuLib = import ./nix/qemu.nix { inherit pkgs; };
      rootfsSrc = pkgs.lib.fileset.toSource {
        root = ./.;
        fileset = pkgs.lib.fileset.unions [
          ./build.zig
          ./build.zig.zon
          ./build
          ./src
          ./etc
        ];
      };

      mkBoard = boardPath:
        let
          board = import boardPath;
          kernel = import ./nix/kernel.nix {
            inherit pkgs llvmPackages board;
          };
          buildOotModule = import ./nix/modules/default.nix {
            inherit pkgs kernel;
          };
          smokeOotModule = buildOotModule {
            pname = "smoke-oot";
            src = ./nix/modules/smoke-oot;
          };
          mergedModules = imageLib.mergedModules {
            inherit kernel;
            ootModules = [ smokeOotModule ];
          };
          rootfs = imageLib.mkRootfs {
            inherit zig mergedModules patchedDeps;
            src = rootfsSrc;
          };
          initramfs = imageLib.mkInitramfs {
            inherit rootfs;
          };
          tfa = import ./nix/boot/tfa.nix {
            inherit pkgs llvmPackages;
            plat = board.tfaPlat;
          };
          uboot = import ./nix/boot/uboot.nix {
            inherit pkgs llvmPackages board;
            baseDefconfig = board.ubootDefconfigBase;
            tfa = if board.tfaPlat == "qemu" then null else tfa;
          };
          squashfs = imageLib.mkSquashfs {
            inherit rootfs;
          };
          diskImage = imageLib.mkDiskImage {
            inherit board kernel squashfs;
            extlinuxConf = board.extlinuxDiskConf;
          };
          sbom = import ./nix/sbom.nix {
            inherit pkgs zig kernel smokeOotModule rootfs patchedDeps uboot tfa;
            buildZigZon = ./build.zig.zon;
          };
        in
        {
          inherit board kernel smokeOotModule mergedModules rootfs initramfs uboot tfa squashfs diskImage sbom;
        };

      qemuBoardSet = mkBoard ./boards/qemu-arm64/board.nix;

      qemuSmoke = qemuLib.mkQemuSmoke {
        board = qemuBoardSet.board;
        inherit (qemuBoardSet) kernel initramfs;
      };
      qemuUbootSmoke = qemuLib.mkQemuUbootSmoke {
        board = qemuBoardSet.board;
        inherit (qemuBoardSet) uboot kernel initramfs;
        extlinuxConf = qemuBoardSet.board.extlinuxConf;
      };
      qemuDiskSmoke = qemuLib.mkQemuDiskSmoke {
        board = qemuBoardSet.board;
        inherit (qemuBoardSet) uboot diskImage;
      };
    in
    {
      packages.${system} = {
        inherit (qemuBoardSet) kernel smokeOotModule mergedModules rootfs initramfs squashfs sbom;
        disk-image-qemu = qemuBoardSet.diskImage;
        uboot-qemu = qemuBoardSet.uboot;
        tfa-qemu = qemuBoardSet.tfa;
        inherit busybox;
        boards = {
          qemu-arm64 = qemuBoardSet;
        };
      };

      apps.${system} = {
        qemu-smoke = {
          type = "app";
          program = "${qemuSmoke}/bin/qemu-smoke";
        };
        qemu-uboot-smoke = {
          type = "app";
          program = "${qemuUbootSmoke}/bin/qemu-uboot-smoke";
        };
        qemu-disk-smoke = {
          type = "app";
          program = "${qemuDiskSmoke}/bin/qemu-disk-smoke";
        };
      };

      devShells.${system}.default = pkgs.mkShellNoCC {
        packages = [
          zig
          llvmPackages.clang-unwrapped
          llvmPackages.lld
          llvmPackages.llvm
          pkgs.qemu
          pkgs.dtc
          pkgs.squashfsTools
          pkgs.genimage
          pkgs.ubootTools
          pkgs.kmod
          pkgs.cpio
          pkgs.file
          pkgs.python3
        ];

        shellHook = ''
          mkdir -p deps
          ${pkgs.lib.concatStringsSep "\n" (pkgs.lib.mapAttrsToList (name: dep: ''
            ln -sfn "${dep}" "deps/${name}"
          '') patchedDeps)}
        '';
      };
    };
}
