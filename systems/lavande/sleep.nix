{
  config,
  inputs,
  pkgs,
  username,
  ...
}:

# Screen-off suspend (s2idle) for the c1s, whatever the desktop: VibeOS's
# sleepd (written for the r8s, same Exynos 990), which suspends the kernel
# itself as Android does and stays awake for calls, SMS (cpd-call/cpd-sms
# wakeup sources), ALSA/Bluetooth audio, logind/session inhibitors and the
# modem driver's CP2AP_WAKE hold. logind's suspend targets stay disabled
# (devices/samsung-c1s/default.nix): nothing else may suspend the phone.
#
# Validated 13-12 by hand (pm_test freezer/devices, then a real 20 s s2idle
# woken by the s2mps19 RTC, modem and Wi-Fi fine after):
#  - brcmfmac (BCM4375, IPC rev7) never ACKs H2D_HOST_D3_INFORM, so its
#    suspend fails with -EIO and aborts every sleep: the hooks unbind it when
#    the screen goes off and bind it back when it comes on (firmware reload,
#    reconnected in ~3 s). Screen off, data goes over LTE, whose packets do
#    wake the phone (CP2AP_WAKE).
#  - s5123-cp refuses with -EBUSY while the PCIe link is up (~100 ms every
#    few seconds): sleepd tries again.
let
  sleepd =
    (pkgs.callPackage "${inputs.vibeos-nix}/pkgs/sleepd.nix" {
      vibeos-src = inputs.vibeos-nix.inputs.vibeos;
    })
      {
        name = "c1s-sleepd";
        confFile = "r8s-sleepd.conf";
        confPath = "/etc/c1s-sleepd.conf";
        nosleepArg = "c1s.nosleep";
        # brcmfmac is unbound while the screen is off: no Wi-Fi wake IRQ
        wifiWakeIrq = "none";
      };

  # Under Plasma Mobile there is no org.gnome.ScreenSaver: follow the panel's DPMS.
  c1sSleepd = sleepd.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./sleepd-panel-dpms.patch ];
  });

  wifiHook = pkgs.writeShellScript "c1s-sleep-wifi" ''
    set -u
    export PATH=${pkgs.coreutils}/bin
    drv=/sys/bus/pci/drivers/brcmfmac
    state=/run/c1s-sleepd/wifi-unbound
    mkdir -p /run/c1s-sleepd
    case "''${1:-}" in
      before)
        for dev in "$drv"/0000:*; do
          [ -e "$dev" ] || continue
          id=''${dev##*/}
          echo "$id" >> "$state"
          echo "$id" > "$drv/unbind"
        done
        ;;
      after)
        [ -f "$state" ] || exit 0
        sort -u "$state" | while read -r id; do
          [ -e "$drv/$id" ] || echo "$id" > "$drv/bind"
        done
        rm -f "$state"
        ;;
    esac
  '';
  # Doze, as Android does it: screen off, the session's apps are frozen (cgroup
  # v2 freezer) so that they stop talking over LTE. Every packet wakes the CP,
  # which wakes the AP (CP2AP_WAKE), and the 5 s awake after each wake let them
  # send more: 14-12, a 15 min ride slept 83 s in all, in 1-5 s pieces. Every
  # 15 min an RTC-backed timer thaws them for 30 s, under a sleep inhibitor,
  # so that they sync (messages, notifications). Calls, SMS and MMS go through
  # the modem and its daemons, which are never frozen, nor are alarms.
  dozeUser = username;
  dozeFlag = "/run/c1s-sleepd/doze";
  doze = pkgs.writeShellScript "c1s-doze" ''
    set -u
    export PATH=${pkgs.coreutils}/bin:${pkgs.systemd}/bin
    # telephony, alarms and the session plumbing stay awake
    keep() {
      case "$1" in
        *Calls* | *Chatty* | *modem.daemon* | *telephony.daemon* | mmsd* | exynos-callaudiod* | \
          *kclockd* | dbus* | app-dbus* | dconf* | xdg-* | geoclue* | obex* | *secretservice*) return 0 ;;
      esac
      return 1
    }
    # systemd's own freezer (cgroup v2), one unit at a time
    set_frozen() {
      verb=thaw
      [ "$1" = 1 ] && verb=freeze
      systemctl --user -M ${dozeUser}@ list-units --plain --no-legend --state=running 'app-*' \
        | while read -r unit _; do
          keep "$unit" || systemctl --user -M ${dozeUser}@ "$verb" "$unit" 2>/dev/null
        done
    }
    case "''${1:-}" in
      start)
        mkdir -p /run/c1s-sleepd
        touch ${dozeFlag}
        set_frozen 1
        systemctl start --no-block c1s-doze-sync.timer
        ;;
      stop)
        rm -f ${dozeFlag}
        systemctl stop --no-block c1s-doze-sync.timer
        set_frozen 0
        ;;
      sync)
        [ -e ${dozeFlag} ] || exit 0
        set_frozen 0
        systemd-inhibit --what=sleep --who=c1s-doze --why="apps syncing" sleep 30
        # the screen may have come on meanwhile
        [ -e ${dozeFlag} ] && set_frozen 1
        ;;
    esac
  '';

  # KWin turns the panel back on at any input: screen off, a touch in the
  # pocket during the few seconds awake after a modem wake lit it up and kept
  # it on the lock screen (14-12: 7 min, no power key). The kernel inhibits
  # the touchscreen and the pen while the screen is off; the power key stays.
  touchHook = pkgs.writeShellScript "c1s-sleep-touch" ''
    export PATH=${pkgs.coreutils}/bin
    for dev in /sys/class/input/input*; do
      case "$(cat "$dev/name" 2>/dev/null)" in
        s6sy761 | "Wacom W9020 Digitizer") echo "$1" > "$dev/inhibited" ;;
      esac
    done
  '';

  sleepHook = pkgs.writeShellScript "c1s-sleep-hook" ''
    case "''${1:-}" in
      before)
        ${touchHook} 1
        ${wifiHook} before
        ${doze} start
        ;;
      after)
        ${touchHook} 0
        ${doze} stop
        ${wifiHook} after
        ;;
    esac
  '';
in
{
  environment.etc."c1s-sleepd.conf".text = ''
    [sleep]
    before_sleep=${sleepHook} before
    after_sleep=${sleepHook} after
    enabled=true
    # after the screen goes off
    delay=5
    # awake after a wake (the modem, the power key, the charger)
    wake_hold=5
    wifi_hold=2
    # the panel does not keep an AOD here: no clock wake-ups
    aod_clock=false
    # the modem's start-up file requests come in the first minutes
    boot_grace=150
    poll=10
    # s2idle only: deep (PSCI SYSTEM_SUSPEND) is untested on the Exynos 990
    state=freeze
  '';

  environment.systemPackages = [ c1sSleepd ];

  systemd.services.c1s-sleepd = {
    description = "c1s screen-off suspend (VibeOS sleepd)";
    wantedBy = [ "multi-user.target" ];
    restartTriggers = [ config.environment.etc."c1s-sleepd.conf".source ];
    serviceConfig = {
      ExecStart = "${c1sSleepd}/sbin/c1s-sleepd";
      Restart = "on-failure";
      # leave Wi-Fi bound and the apps thawed if the daemon stops with the screen off
      ExecStopPost = "${sleepHook} after";
    };
  };

  # On a computer's USB port (SDP/CDP, not a wall charger's DCP), stay awake:
  # each sleep drops the USB gadget, and the computer saw the phone go and
  # come back with every modem wake. sleepd honours logind's sleep inhibitors;
  # udev re-evaluates the condition when the cable or its role changes.
  systemd.services.c1s-usb-host-awake = {
    description = "Stay awake while a computer is on the USB port";
    wantedBy = [ "multi-user.target" ];
    unitConfig.ConditionPathExists = "/sys/class/power_supply/max77705-usbc";
    serviceConfig = {
      ExecCondition = pkgs.writeShellScript "c1s-usb-host" ''
        p=/sys/class/power_supply/max77705-usbc
        [ "$(cat $p/online)" = 1 ] || exit 1
        case "$(cat $p/usb_type)" in
          *"[SDP]"* | *"[CDP]"*) exit 0 ;;
        esac
        exit 1
      '';
      ExecStart = "${pkgs.systemd}/bin/systemd-inhibit --what=sleep --who=usb-host --why='a computer is on the USB port' ${pkgs.coreutils}/bin/sleep infinity";
    };
  };
  services.udev.extraRules = ''
    SUBSYSTEM=="power_supply", KERNEL=="max77705-usbc", ACTION=="change", RUN+="${pkgs.systemd}/bin/systemctl restart --no-block c1s-usb-host-awake.service"
  '';

  systemd.timers.c1s-doze-sync = {
    description = "Thaw the dozing apps every 15 min";
    timerConfig = {
      OnActiveSec = "15min";
      OnUnitActiveSec = "15min";
      AccuracySec = "30s";
      # RTC alarm: wakes the phone out of s2idle
      WakeSystem = true;
    };
  };

  systemd.services.c1s-doze-sync = {
    description = "Let the dozing apps sync for 30 s";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${doze} sync";
    };
  };
}
