{
  config,
  lib,
  pkgs,
  ...
}:

{
  options.c1s.desktop = lib.mkOption {
    type = lib.types.enum [
      "phosh"
      "plasma-mobile"
      "vibeos"
    ];
    default = "plasma-mobile";
    description = "Desktop environment selected for this c1s configuration.";
  };

  config = lib.mkIf (config.c1s.desktop == "plasma-mobile") {
    services.desktopManager.phosh.enable = lib.mkForce false;
    services.desktopManager.plasma6.enable = true;

    # Use the phone's short power-button press to lock, not to power off.
    services.logind.settings.Login.HandlePowerKey = "lock";
    systemd.services.systemd-logind.restartTriggers = [
      config.environment.etc."systemd/logind.conf".source
    ];

    services.displayManager = {
      sddm = {
        enable = true;
        wayland.enable = true;
      };
      autoLogin = {
        enable = true;
        user = "alice";
      };
      defaultSession = "plasma-mobile";
      sessionPackages = [ pkgs.kdePackages.plasma-mobile ];
    };

    environment.systemPackages = with pkgs.kdePackages; [
      bluez-qt # QML org.kde.bluezqt, requis par BluetoothInfo du shell mobile
      plasma-mobile
      plasma-nano
      plasma-keyboard
      plasma-dialer
      qmlkonsole
      kalk
      kclock
      kweather
      angelfish
    ];
  };
}
