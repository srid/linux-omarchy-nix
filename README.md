# linux-omarchy-nix

**The Omarchy kernel, packaged for Nix.** Kernel.org Linux 7.3.6 plus the
121 kernel patches and kernel config that [Omarchy](https://omarchy.org) ships,
applied at build time from a pinned flake input.

If you are here, you probably have an Intel laptop from the last year or two and
something on it does not work under a nixpkgs kernel.

## The camera that never turned on

A Dell XPS 16 with a Panther Lake chip. The webcam is detected — it shows up in
the media graph, links are ENABLED, `/dev/video32` exists, every app happily opens
it — and delivers nothing. The Intel camera HAL logs:

```
CamHAL[ERR] readlink sysName /sys/dev/char/0:0 failed ret -1
CamHAL[ERR] MediaControl: set format ov08x40 4-0036 ... failed
CamHAL[ERR] VIDIOC_STREAMON error: Broken pipe
```

The cause is one missing line. The sensor sits behind an Intel CVS bridge, and
when it binds, that bridge creates the media link and returns — it never registers
subdev nodes. So the sensor never gets a `/dev/v4l-subdev*` node, and the HAL has
nothing to open. Linux 7.3.6 has the sensor-node fix upstream, but still no
USBIO reset/resume handling for the i2c bridge the sensor hangs off.

Omarchy's tree carries the remaining USBIO fix.[^1] With this kernel the same
machine boots and prints what you want to see:

```
kernel: intel_ipu7_isys … bind Intel CVS nlanes is 2 port is 0
kernel: intel_ipu7_isys … All sensor registration completed.
$ ls /dev/v4l-subdev*
… /dev/v4l-subdev5  ov08x40 13-0036
```

That node is the whole ballgame.

## Why not the NixOS kernel?

Nixpkgs kernels are mainline with a nixpkgs config. That is the right default —
newer source, tested config, nixpkgs hardening. This package trades those for a
pile of hardware fixes that upstream has not merged yet:[^2]

- **Cameras** on Panther Lake / Lunar Lake — USBIO reset/resume, IPU7 MMU
  cleanup, CVS/ipu-bridge and OV08X40 quirks.
- **Displays** — i915/xe panel replay and PSR quirks for specific Dell panels,
  FBC, Xe3 bandwidth, EDID fixes.
- **Audio** — SOF/HDA quirks for machine-specific speaker and mic setups.
- **Thunderbolt/USB4** — PCIe rescan after tunnel, UCSI recovery, xHCI fixes.
- **Everything else** — btintel/btusb power-state races, PCI/VMD quirks, hwmon,
  ACPI power resources.

Use it when you need those. Stay on nixpkgs otherwise — this is a 7.3.x kernel
with an Arch-derived config, not a newer one with nixpkgs'.

## What's in it

121 kernel patches from the pinned input,[^4] in groups:

| Group | # | Examples |
|---|---|---|
| build | 2 | Arch base config, `-O3` kbuild |
| schedulers | 11 | BORE 7.0.1, ADIOS 3.3, EEVDF lag and reweight fixes |
| pm / mm / crypto | 7 | suspend, zstd dispatch, lockdown, ACPI checks |
| filesystems | 3 | btrfs zstd decompress, VFS |
| display (drm) | 28 | i915/xe panel replay + PSR quirks (XPS 13/14/16), FBC, Xe3 bandwidth, AMD HDMI FRL |
| sound / camera / input | 14 | XPS 13 SOF, IPU7 MMU cleanup, USBIO reset/resume, OV08X40, touchpad |
| usb / bt / wifi | 11 | PCIe rescan after tunnel, xHCI fixes, UCSI recovery, btintel, brcmfmac |
| pci / acpi | 12 | VMD quirks, AMD IOMMU perfopt, ACPI power resources |
| hwmon / platform | 10 | sensor updates, battery hooks, s2idle |
| xe / mm shrinkers | 23 | opportunistic compaction, Xe shrinker, TTM LRU, swap-in drain |

Exact list for the pinned input: `just patches`.

## Upstream reading

- Omarchy itself: <https://omarchy.org>
- The PKGBUILD this wraps — patch files, `config.x86_64`, signatures:
  <https://github.com/omacom/omarchy-pkgs/tree/master/pkgbuilds/linux-omarchy>
- The packaging tree: <https://github.com/omacom/omarchy-pkgs>

## Use it

```nix
{
  inputs.linux-omarchy-nix.url = "github:srid/linux-omarchy-nix";
  inputs.linux-omarchy-nix.inputs.nixpkgs.follows = "nixpkgs";

  # in a NixOS module
  boot.kernelPackages = pkgs.linuxPackagesFor
    inputs.linux-omarchy-nix.packages.${pkgs.stdenv.hostPlatform.system}.default;
}
```

`linuxPackagesFor` rebuilds out-of-tree module packages against it, which is what
`services.v4l2-relayd` needs. Reboot to run the new kernel. One NixOS papercut to
know about.[^3]

## Camera and power packages

Omarchy's userspace pieces live here too, so consumers do not carry their own
patch URLs or hashes:

```nix
{
  inputs.linux-omarchy-nix.url = "github:srid/linux-omarchy-nix";
  inputs.linux-omarchy-nix.inputs.nixpkgs.follows = "nixpkgs";
}
```

- `overlays.default` applies Omarchy's `ipu7-camera-bins`,
  `ipu75xa-camera-hal`, `v4l2-relayd`, and `intel-lpmd` revisions. The patch
  files come from the pinned `omarchy-pkgs` input; only the Intel source commits
  and hashes are pinned in this repository.
- `nixosModules.tuning` enables `intel-lpmd`, HWP dynamic boost, AC/battery
  profile switching, the desktop VM/TCP defaults, and the 4 GiB Mesa shader
  cache.

```nix
{
  nixpkgs.overlays = [ inputs.linux-omarchy-nix.overlays.default ];
  imports = [ inputs.linux-omarchy-nix.nixosModules.tuning ];
  omarchy.tuning.enable = true;
}
```

The module is opt-in because it assumes supported Intel hardware (HWP and
`intel-lpmd`).

## Updating

```sh
just update   # bump omarchy-pkgs, read its pkgver, prefetch the tarball, rewrite sources.nix
just status   # what is pinned
just build
```

Nothing is vendored here: the patches and the config come from the
`omarchy-pkgs` input, so `flake.lock` is the single pin.

---

[^1]: Linux 7.3.6 has `0548 media-cvs-sensor-node-in-bound-callback` upstream, so
    the kernel no longer patches it in. Omarchy still carries `0551
    usbio-reset-resume-sabre` (gpio-usbio reset/resume) and `0550
    media-ipu7-clean-up-mmus-after-auxiliary-devices`. The config enables
    `CONFIG_VIDEO_INTEL_IPU7`, `CONFIG_IPU_BRIDGE`, `CONFIG_VIDEO_INTEL_CVS`,
    `CONFIG_VIDEO_OV08X40`, and the USBIO stack (`CONFIG_I2C_USBIO`,
    `CONFIG_GPIO_USBIO`, `CONFIG_USB_USBIO`).

[^2]: Source `linux-7.3.6.tar.xz` from kernel.org; every four-digit kernel patch
    in `pkgbuilds/linux-omarchy/` of the pinned input, in numeric-prefix order;
    that input's `config.x86_64`. The `ipu7-*` and `nvidia580-*` patches in the
    same directory belong to Omarchy's out-of-tree modules and are skipped.
    `x86_64-linux` only. Not affiliated with Omarchy, Basecamp or Arch — this is
    Nix packaging of their PKGBUILD, nothing more. This packaging is MIT; the
    patches and config are MIT from `omarchy-pkgs` (© David Heinemeier Hansson);
    the kernel itself is GPL-2.0-only.

[^4]: Group counts are from the pinned input; run `just patches` for the names.
    Upstream keeps the same numeric prefixes, so the numbers are stable enough
    to grep against their tree.

[^3]: `v4l2loopback` 0.15.4 runs `depmod` inside its own output (its Makefile
    delegates to the kernel's `modules_install`), which collides with the kernel's
    module tree when `boot.extraModulePackages` merges them. If you hit it, extend
    the package set with `makeFlags = old.makeFlags ++ [ "DEPMOD=true" ]`.
