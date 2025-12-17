# The Polyglot NixOS Image

This is a demo of building bootable [NixOS](https://nixos.org/) disk images that work on multiple architectures. In principle, this works on all [UEFI](https://en.wikipedia.org/wiki/UEFI) platforms. For now, we use the following well supported platforms in NixOS:

- Intel/AMD `x86_64`
- ARM `aarch64`
- RISC-V `riscv64`

We will build _one_ disk image that boots on all these platforms.

## How to build the image?

Just build the default package via:

```shell
$ nix build
```

As this cross-compiles code for `aarch64` and `riscv64`, which is usually not found in `cache.nixos.org`, this will take a while. You can use [nom](https://github.com/maralorn/nix-output-monitor) to see what's going on:

```shell
$ nom build
```

When this process is done, you will have a disk image in `/result/boot-volume.raw`.

## How to run the image?

You can use any VMM that supports UEFI to run these. They _should_ also run on real hardware (not tested!). For convenience, I've included the necessary [Qemu](https://www.qemu.org/) magic in the shell environment:

```shell
$ nix develop
$ qemu-efi riscv64 result/boot-volume.raw # or x86_64 or aarch64
```

## How does this work?

We build [UKIs](https://wiki.archlinux.org/title/Unified_kernel_image) for each architecture and put them into their default locations on the UEFI System Partition. These default locations are architecture-dependent.

Each UKI refers to a different NixOS top-level store path. We take all of those and their transitive closure and pack them into one big compressed read-only partition that eventually is mounted at `/nix/store`. So each architecture uses the same store and we save some bits compared to packing them all individually.

## Limitations

Of course, there are limitations. For now, all architectures share the same `/var`. This is probably a bad idea for any serious use, because programs might not share a compatible data format between architectures.
