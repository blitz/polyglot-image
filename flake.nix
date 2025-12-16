{
  description = "A very basic flake";

  inputs = {
    nixpkgs.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.xz";
  };

  outputs =
    { self, nixpkgs }:
    let
      buildArch = "x86_64-linux";
      archs = [
        "x86_64-linux"
        "aarch64-linux"
        "riscv64-linux"
      ];

      storeLabel = "store";
      varUuid = "4d21b016-b534-45c2-a9fb-5c16e091fd2d"; # well-known

      mkNixos =
        arch:
        nixpkgs.lib.nixosSystem {
          modules = [
            {
              nixpkgs.buildPlatform = buildArch;
              nixpkgs.hostPlatform = arch;
            }

            (
              { lib, ... }:
              {
                services.getty.autologinUser = "root";
                boot.initrd.systemd.enable = true; # for system.etc.overlay

                # Minimize
                boot.loader.grub.enable = false;
                system.switch.enable = false;
                nix.enable = false;
                system.etc.overlay.enable = true;
                systemd.sysusers.enable = true;
                system.disableInstallerTools = true;
                programs.less.lessopen = null;
                programs.command-not-found.enable = false;
                boot.enableContainers = false;
                environment.defaultPackages = [ ];

                # We could simplify this by reusing the repart config.
                fileSystems = {
                  "/" = {
                    fsType = "tmpfs";
                    options = [
                      "size=20%"
                    ];
                  };

                  # We use a single shared /var for all architectures. This is
                  # probably bad. :-D
                  "/var" = {
                    device = "/dev/disk/by-partuuid/${varUuid}";
                    fsType = "xfs";
                  };

                  "/nix/store" = {
                    device = "/dev/disk/by-partlabel/${storeLabel}";
                    fsType = "erofs";
                  };
                };

                # Differentiate the UKIs of each architecture.
                boot.uki.name = "boot-${arch}";

                system.stateVersion = lib.trivial.release;
              }
            )
          ];
        };

      repartModule =
        { modulesPath, lib, ... }:
        {
          imports = [
            "${modulesPath}/image/repart.nix"
          ];

          # Do we actually need this?
          system.stateVersion = lib.trivial.release;
          nixpkgs.buildPlatform = buildArch;
          nixpkgs.hostPlatform = buildArch;

          image.repart = {
            name = "boot-volume";

            mkfsOptions.erofs = [
              "-E" "force-inode-compact" # We don't care about timestamps.
              "-E" "all-fragments,dedupe,fragdedupe=full"
            ];

            partitions = {
              "esp" = {
                # Install each architecture's UKI as default boot item.
                contents = lib.attrsets.mergeAttrsList (
                  builtins.map (
                    arch:
                    let
                      nixosConfig = self.nixosConfigurations."${arch}";
                      efiArch = nixosConfig.pkgs.stdenv.hostPlatform.efiArch;
                      config = nixosConfig.config;
                    in
                    {
                      "/EFI/BOOT/BOOT${lib.toUpper efiArch}.EFI".source =
                        "${config.system.build.uki}/${config.system.boot.loader.ukiFile}";
                    }
                  ) archs
                );

                repartConfig = {
                  Type = "esp";
                  UUID = "c12a7328-f81f-11d2-ba4b-00a0c93ec93b"; # Well known
                  Format = "vfat";
                  SizeMinBytes = "256M";
                  SplitName = "-";
                };
              };
              "store" = {
                storePaths = builtins.map (
                  arch: self.nixosConfigurations."${arch}".config.system.build.toplevel
                ) archs;
                nixStorePrefix = "/";
                repartConfig = {
                  Type = "linux-generic";
                  Label = storeLabel;
                  Format = "erofs";
                  Compression = "zstd";
                  ReadOnly = "yes";
                  Minimize = "on";

                };
              };

              # Persistent storage
              "var" = {
                repartConfig = {
                  Type = "var";
                  UUID = varUuid;
                  Format = "xfs";
                  Label = "nixos-persistent";
                  Minimize = "off";

                  SizeMinBytes = "1G";
                  SizeMaxBytes = "1G";
                };
              };
            };
          };
        };

      image = nixpkgs.lib.nixosSystem {
        modules = [
          repartModule
        ];
      };
    in
    {

      nixosConfigurations = builtins.listToAttrs (
        builtins.map (arch: {
          name = arch;
          value = mkNixos arch;
        }) archs
      );

      packages.${buildArch} = {
        default = image.config.system.build.image;
        qemu-efi = nixpkgs.legacyPackages.${buildArch}.callPackage ./qemu-efi.nix { };
      };

      devShells.${buildArch}.default = nixpkgs.legacyPackages.${buildArch}.mkShell {
        packages = [ self.packages.${buildArch}.qemu-efi ];
      };
    };
}
