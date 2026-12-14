{
  config,
  inputs,
  pkgs,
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
in
{
  environment.etc."c1s-sleepd.conf".text = ''
    [sleep]
    before_sleep=${wifiHook} before
    after_sleep=${wifiHook} after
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
      # leave Wi-Fi bound if the daemon stops with the screen off
      ExecStopPost = "${wifiHook} after";
    };
  };
}
