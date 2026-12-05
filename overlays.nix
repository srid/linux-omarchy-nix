# Omarchy's userspace camera and power packages.
#
# The patch files come from the same pinned `omarchy-pkgs` input as the kernel,
# so `flake.lock` remains the single pin. Sources that Omarchy builds from
# Intel's repositories are pinned by commit here because the upstream nixpkgs
# packages are older than Omarchy's tested revisions.
{ omarchy-pkgs }:
final: prev:
let
  omarchy = path: "${omarchy-pkgs}/pkgbuilds/${path}";
in
{
  # Match the binary image-processing libraries to Omarchy's HAL revision.
  ipu7-camera-bins = prev.ipu7-camera-bins.overrideAttrs (_: {
    version = "omarchy-403c67d";
    src = prev.fetchFromGitHub {
      owner = "intel";
      repo = "ipu7-camera-bins";
      rev = "403c67db6b279dd02752f11db6a34552f31a3ac5";
      hash = "sha256-Sj1jBOOegTk8tdmDN06MYEa7KmutnfSb5AEhXhoQkSc=";
    };
  });

  # Omarchy's HAL routes through the Intel CVS bridge and carries the ISP
  # fixes measured on the Dell XPS 16 DA16260.
  ipu75xa-camera-hal =
    (prev.ipu75xa-camera-hal.override {
      ipu7-camera-bins = final.ipu7-camera-bins;
    }).overrideAttrs
      (old: {
        version = "omarchy-b1f6ebe";
        src = prev.fetchFromGitHub {
          owner = "intel";
          repo = "ipu7-camera-hal";
          rev = "b1f6ebef12111fb5da0133b144d69dd9b001836c";
          hash = "sha256-fz3ALh2F57NWYU6D1XuKfAzES2754GfZr1xQBwfkG3U=";
        };
        patches = (old.patches or [ ]) ++ [
          (omarchy "intel-ipu7-camera/0005-camhal-MediaControl-route-through-Intel-CVS-bridge.patch")
          (omarchy "intel-ipu7-camera/0006-camhal-ipu75xa-ov08x40-Intel-CVS-formats.patch")
          (omarchy "intel-ipu7-camera/0008-camhal-honor-the-reduced-YUV-color-range.patch")
          (omarchy "intel-ipu7-camera/0010-camhal-scale-analog-gain-codes-to-the-ov08x40-driver-units.patch")
          (omarchy "intel-ipu7-camera/0011-camhal-fall-back-to-the-default-ISP-tuning-when-the-mode-is-missing.patch")
        ];
      });

  # Omarchy's idle-reset fix lets successive browser sessions reopen the
  # loopback camera without leaving the hardware pipeline running idle.
  v4l2-relayd = prev.v4l2-relayd.overrideAttrs (old: {
    version = "0.2.0";
    src = prev.fetchurl {
      url = "https://gitlab.com/vicamo/v4l2-relayd/-/archive/upstream/0.2.0/v4l2-relayd-upstream-0.2.0.tar.gz";
      sha256 = "0c063edf18dcc6edcdef46e695128cfc2b2d60964ea8538c7e79a2454310c53d";
    };
    patchFlags = [ "-p0" ];
    patches = (old.patches or [ ]) ++ [
      (omarchy "v4l2-relayd/0001-reset-output-on-idle.patch")
      (omarchy "v4l2-relayd/0002-escape-optional-splashsrc-expansion.patch")
    ];
  });

  # Omarchy's intel-lpmd revision, which carries upstream's fix keeping
  # SETTING_RESTORE off power-profiles-daemon's EPB (intel/intel-lpmd#151),
  # plus Omarchy's patches in its PKGBUILD order: wait for the workload_hint
  # sysfs before enabling WLT hints, and per-SoC tuning (Panther Lake low-power
  # mode on, DC slider 1/1; Arrow Lake-H, Lunar Lake, Wildcat Lake).
  intel-lpmd = prev.intel-lpmd.overrideAttrs (old: {
    version = "omarchy-3afa9c0";
    src = prev.fetchFromGitHub {
      owner = "intel";
      repo = "intel-lpmd";
      rev = "3afa9c076467963b618b50ff55b2d2db37936b5c";
      hash = "sha256-N4KuTxqSENfLbqM3L5+tyosXvArvXa1FvziEtCf1ee4=";
    };
    patches = (old.patches or [ ]) ++ [
      (omarchy "intel-lpmd/wlt-wait-for-sysfs.patch")
      (omarchy "intel-lpmd/arrow-lake-h-tuning.patch")
      (omarchy "intel-lpmd/lunar-lake-tuning.patch")
      (omarchy "intel-lpmd/panther-lake-auto-lpm.patch")
      (omarchy "intel-lpmd/wildcat-lake-tuning.patch")
    ];
  });
}
