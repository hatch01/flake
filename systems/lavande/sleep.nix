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
#  - brcmfmac (BCM4375, IPC rev7) failed its suspend (no D3 ACK) until kernel
#    patch 0038 (mailbox data over the control ring): the Wi-Fi was unbound at
#    screen-off. It now stays up while the phone sleeps. Measured 16-12, screen
#    off: unbound (data over LTE, the CP waking the AP every 2-3 s) ~1130 mA,
#    kept ~350 mA. No wake-on-WLAN yet: Wi-Fi traffic waits for the next wake.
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
        # no wake-on-WLAN set up yet: no Wi-Fi wake IRQ
        wifiWakeIrq = "none";
      };

  # Under Plasma Mobile there is no org.gnome.ScreenSaver: follow the panel's DPMS.
  c1sSleepd = sleepd.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      ./sleepd-panel-dpms.patch
      # audio holds it awake (music, screen off): doze anyway, see below
      ./sleepd-doze-on-audio.patch
    ];
  });

  # Doze, as Android does it: screen off, the session's apps are frozen (cgroup
  # v2 freezer) so that they stop talking over LTE. Every packet wakes the CP,
  # which wakes the AP (CP2AP_WAKE), and the 5 s awake after each wake let them
  # send more: 14-12, a 15 min ride slept 83 s in all, in 1-5 s pieces. Every
  # 15 min an RTC-backed timer thaws them for 30 s, under a sleep inhibitor,
  # so that they sync (messages, notifications). Calls, SMS and MMS go through
  # the modem and its daemons, which are never frozen, nor are alarms.
  dozeUser = username;
  dozeFlag = "/run/c1s-sleepd/doze";
  # Mobile data goes down with them: over LTE every packet still wakes the AP
  # through the CP (16-12: data on ~350 mA and asleep 48 % of the time, data
  # off ~280 mA and asleep throughout). The modem stays registered, so calls
  # and SMS still come in; Wi-Fi stays up. Data comes back for each sync and
  # when the screen comes on.
  gsmFlag = "/run/c1s-sleepd/gsm";
  # With no network at all (4G down by the doze, no Wi-Fi), tailscaled kept
  # retrying its servers and DNS (~960 log lines in 12 min, 18-12) in each
  # short wake the modem gives: it is frozen until the next sync or screen on.
  tsFlag = "/run/c1s-sleepd/tailscale";
  # Music with the screen off never lets the phone sleep, and the apps used to
  # stay thawed meanwhile (17-12: Riff over Bluetooth, Firefox, Cinny and
  # Waydroid all awake at ~1 A). sleepd now dozes when audio holds it awake:
  # the units playing audio (PipeWire output streams that run) stay thawed,
  # and mobile data stays up while they play (streaming).
  doze = pkgs.writeShellScript "c1s-doze" ''
    set -u
    export PATH=${pkgs.coreutils}/bin:${pkgs.systemd}/bin:${pkgs.networkmanager}/bin:${pkgs.gawk}/bin:${pkgs.jq}/bin:${pkgs.pipewire}/bin:${pkgs.gnused}/bin:${pkgs.gnugrep}/bin:${pkgs.iproute2}/bin:${pkgs.util-linux}/bin:${config.virtualisation.waydroid.package}/bin
    # the units with a PipeWire output stream that runs (music, a video)
    players() {
      PIPEWIRE_RUNTIME_DIR=/run/user/$(id -u ${dozeUser}) pw-dump 2>/dev/null \
        | jq -r '.[] | select(.type == "PipeWire:Interface:Node") | .info
            | select(.props["media.class"] == "Stream/Output/Audio" and .state == "running")
            | .props["application.process.id"] // empty' \
        | while read -r pid; do
          # "0::<path>"; the path may hold ":" (app-dbus-:1.2-...)
          cg=$(sed -n 's/^0:://p' "/proc/$pid/cgroup" 2>/dev/null) && [ -n "$cg" ] && basename "$cg"
        done
    }
    # Waydroid freezes its container when it is not shown. An Android alarm
    # that fired just before the freeze keeps its EPOLLWAKEUP wakeup source
    # active until system_server reads it, which a frozen one never does: no
    # more sleep (17-12, 08:03-10:20, ~1 A). Thaw it 2 s so it reads, then
    # freeze it again; at each doze and each sync, so at worst 15 min awake.
    # (Dropping CAP_BLOCK_SUSPEND instead stops Android's suspend service and
    # system_server never boots, 18-12.)
    flush_waydroid() {
      waydroid status 2>/dev/null | grep -q '^Container:.*FROZEN' || return 0
      waydroid container unfreeze >/dev/null 2>&1
      sleep 2
      waydroid container freeze >/dev/null 2>&1
    }
    data_down() {
      [ -z "$(players)" ] || return 0
      con=$(nmcli -t -f NAME,TYPE connection show --active | awk -F: '$2 == "gsm" { print $1; exit }')
      [ -n "$con" ] || return 0
      printf '%s' "$con" > ${gsmFlag}
      nmcli connection down "$con" >/dev/null 2>&1
    }
    data_up() {
      [ -e ${gsmFlag} ] || return 0
      nmcli connection up "$(cat ${gsmFlag})" >/dev/null 2>&1
      rm -f ${gsmFlag}
    }
    ts_pause() {
      [ -z "$(ip route show default)" ] || return 0
      systemctl freeze tailscaled.service 2>/dev/null && touch ${tsFlag}
    }
    ts_resume() {
      [ -e ${tsFlag} ] || return 0
      systemctl thaw tailscaled.service 2>/dev/null
      rm -f ${tsFlag}
    }
    # KDE Connect (an app-* unit) was frozen with the rest: the PC then saw the
    # phone paired but unreachable until someone pressed refresh (18-12).
    # Announce it again once thawed.
    kdeconnect_refresh() {
      cli=${config.programs.kdeconnect.package}/bin/kdeconnect-cli
      [ -x "$cli" ] || return 0
      runuser -u ${dozeUser} -- env DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u ${dozeUser})/bus \
        "$cli" --refresh >/dev/null 2>&1 &
    }
    # telephony, alarms and the session plumbing stay awake
    keep() {
      case " $playing " in *" $1 "*) return 0 ;; esac
      case "$1" in
        *Calls* | *Chatty* | *modem.daemon* | *telephony.daemon* | mmsd* | exynos-callaudiod* | \
          *kclockd* | dbus* | app-dbus* | dconf* | xdg-* | geoclue* | obex* | *secretservice*) return 0 ;;
      esac
      return 1
    }
    # systemd's own freezer (cgroup v2), one unit at a time
    set_frozen() {
      verb=thaw
      playing=
      if [ "$1" = 1 ]; then
        verb=freeze
        playing=$(players | tr '\n' ' ')
      fi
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
        data_down
        ts_pause
        flush_waydroid
        systemctl start --no-block c1s-doze-sync.timer
        ;;
      stop)
        rm -f ${dozeFlag}
        systemctl stop --no-block c1s-doze-sync.timer
        ts_resume
        data_up &
        set_frozen 0
        wait
        kdeconnect_refresh
        ;;
      sync)
        [ -e ${dozeFlag} ] || exit 0
        systemd-inhibit --what=sleep --who=c1s-doze --why="apps syncing" "$0" sync-awake
        ;;
      sync-awake)
        ts_resume
        data_up
        set_frozen 0
        sleep 30
        # the screen may have come on meanwhile
        if [ -e ${dozeFlag} ]; then
          set_frozen 1
          data_down
          ts_pause
        fi
        flush_waydroid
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
            ${doze} start
        ;;
      after)
        ${touchHook} 0
        ${doze} stop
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
    # the panel's DPMS is polled (no event under Plasma): the touchscreen,
    # inhibited while the screen is off, came back up to 10 s after the
    # power key (16-12, "5 s of dead touch"). Read every second while awake.
    poll=1
    # s2idle only: deep (PSCI SYSTEM_SUSPEND) is untested on the Exynos 990
    state=freeze
  '';

  environment.systemPackages = [ c1sSleepd ];

  # Le noyau choisit « deep » (PSCI SYSTEM_SUSPEND) par défaut, mais le
  # firmware ne rend jamais la main : test du 16-12, ni RTC ni Power ne
  # réveillent, reboot forcé. Sans le pilote exynos-pm de Samsung (masques de
  # réveil + poignée de main ACPM avant PSCI) seul s2idle est sûr : on le force
  # pour tout ce qui écrirait « mem » dans /sys/power/state (tmpfiles : la
  # ligne de commande de la boot image ne reprend pas boot.kernelParams).
  systemd.tmpfiles.rules = [ "w /sys/power/mem_sleep - - - - s2idle" ];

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
