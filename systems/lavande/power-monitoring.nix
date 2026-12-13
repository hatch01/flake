{ config, ... }:

{
  imports = [ ../../apps/atop.nix ];
  atop = {
    enable = true;
    # Per-process networking would add an out-of-tree kernel module.
    netatop.enable = false;
  };
  programs.atop.atopacctService.enable = false;
  environment.etc."default/atop".text = ''
    LOGINTERVAL=300
    LOGGENERATIONS=7
  '';
  systemd.services.atop.restartTriggers = [ config.environment.etc."default/atop".source ];

  systemd.services.c1s-battery-sample = {
    description = "Sample phone battery power for comparison with atop";
    unitConfig.ConditionPathExists = "/sys/class/power_supply/max170xx_battery";
    serviceConfig = {
      Type = "oneshot";
      DynamicUser = true;
    };
    script = ''
      set -eu
      supplies=/sys/class/power_supply
      battery=$supplies/max170xx_battery
      current=$(<"$battery/current_avg")
      voltage=$(<"$battery/voltage_now")
      printf 'battery=%s%% net_mW=%s avg_mA=%s voltage_mV=%s temp_deciC=%s usb=%s wireless=%s\n' \
        "$(<"$battery/capacity")" "$((current * voltage / 1000000000))" \
        "$((current / 1000))" "$((voltage / 1000))" "$(<"$battery/temp")" \
        "$(<"$supplies/max77705-usbc/online")" "$(<"$supplies/max77705-wireless/online")"
      for zone in /sys/class/thermal/thermal_zone*; do
        case "$(<"$zone/type")" in
          cpu-*-thermal|gpu-thermal)
            if temperature=$(cat "$zone/temp" 2>/dev/null); then
              printf 'thermal_zone=%s temp_mC=%s\n' "$(<"$zone/type")" "$temperature"
            fi
            ;;
        esac
      done
    '';
  };
  systemd.timers.c1s-battery-sample = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "2min";
      OnUnitActiveSec = "5min";
    };
  };
}
