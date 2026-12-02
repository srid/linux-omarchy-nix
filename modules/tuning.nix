# Omarchy 4.6's desktop power and performance tuning.
#
# This module is opt-in because it assumes supported Intel hardware (HWP and
# intel-lpmd). Apply `overlays.default` separately; it supplies the patched
# intel-lpmd and camera packages.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.omarchy.tuning;

  # Performance on AC, balanced on battery. Any online Mains/USB supply counts
  # as AC, covering USB-C-only laptops where the legacy AC device has no event.
  powerProfileAutoswitch = pkgs.writeShellScript "power-profile-autoswitch" ''
    set -u
    ppd=${pkgs.power-profiles-daemon}/bin/powerprofilesctl

    on_ac=false
    for supply in /sys/class/power_supply/*; do
      [ -r "$supply/online" ] || continue
      case "$(cat "$supply/type" 2>/dev/null)" in
        Mains|USB) ;;
        *) continue ;;
      esac
      if [ "$(cat "$supply/online")" = 1 ]; then
        on_ac=true
        break
      fi
    done

    # PPD can be active before its D-Bus API has loaded the profile list.
    attempts=0
    while ! "$ppd" list 2>/dev/null | grep -q 'balanced:'; do
      attempts=$((attempts + 1))
      [ "$attempts" -ge 50 ] && break
      sleep 0.2
    done

    if $on_ac; then
      "$ppd" set performance 2>/dev/null || "$ppd" set balanced
    else
      "$ppd" set balanced
    fi
  '';
in
{
  options.omarchy.tuning.enable = lib.mkEnableOption "Omarchy's desktop power and performance tuning";

  config = lib.mkIf cfg.enable {
    services.power-profiles-daemon.enable = true;

    # intel-lpmd handles EPP/EPB and LP-E pinning on supported Intel CPUs;
    # PPD keeps ownership of the user-visible profile.
    services.intel-lpmd.enable = true;

    # HWP boosts a core briefly when a thread wakes from I/O. The path is absent
    # on non-HWP CPUs, where tmpfiles treats `w!` as a no-op.
    systemd.tmpfiles.rules = [
      "w! /sys/devices/system/cpu/intel_pstate/hwp_dynamic_boost - - - - 1"
      "w! /sys/kernel/mm/transparent_hugepage/khugepaged/defrag - - - - 0"
    ];

    boot.kernel.sysctl = {
      "vm.compaction_proactiveness" = 0;
      "vm.stat_interval" = 10;
      "net.ipv4.tcp_slow_start_after_idle" = 0;
      "net.ipv4.tcp_notsent_lowat" = 131072;
    };

    # Keep compiled Mesa shaders instead of recompiling after the 1 GiB default.
    environment.sessionVariables.MESA_SHADER_CACHE_MAX_SIZE = "4G";

    systemd.services.power-profile-autoswitch = {
      description = "Select the power profile from the AC/battery state";
      # Start after PPD via its own unit, not multi-user. Ordering after a
      # multi-user-pulled PPD created a cycle and left PPD without profiles.
      wantedBy = [ "power-profiles-daemon.service" ];
      after = [ "power-profiles-daemon.service" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = powerProfileAutoswitch;
      };
    };

    # Re-evaluate only when a Mains or USB supply changes; battery capacity
    # events must not reset a profile the user picked by hand.
    services.udev.extraRules = ''
      SUBSYSTEM=="power_supply", ACTION=="change", ATTR{type}=="Mains", TAG+="systemd", ENV{SYSTEMD_WANTS}+="power-profile-autoswitch.service"
      SUBSYSTEM=="power_supply", ACTION=="change", ATTR{type}=="USB", TAG+="systemd", ENV{SYSTEMD_WANTS}+="power-profile-autoswitch.service"
    '';
  };
}
