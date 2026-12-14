{
  config,
  lib,
  pkgs,
  username,
  ...
}:

let
  # hatch01/nixpkgs@c52f1c4b9ac1, until the pinned nixpkgs-patched includes it.
  plasmaMobile = pkgs.kdePackages.plasma-mobile.overrideAttrs (old: {
    # Match running windows to launchers through their desktop file (case,
    # StartupWMClass, X-Flatpak-RenamedFrom), not only "<app_id>.desktop":
    # otherwise tapping the icon of an app whose app_id differs from its
    # desktop file name starts a second instance (13-12: two FluffyChat
    # instances fighting over their SQLite database, ~7 W for 1 h 45).
    patches = (old.patches or [ ]) ++ [ ./plasma-mobile-match-running-apps.patch ];
    postPatch = (old.postPatch or "") + ''
      substituteInPlace envmanager/config.h \
        --replace-fail /usr/share/applications/org.kde.plasma.keyboard.desktop \
          ${pkgs.kdePackages.plasma-keyboard}/share/applications/org.kde.plasma.keyboard.desktop
    '';
  });
in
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
        user = username;
      };
      defaultSession = "plasma-mobile";
      sessionPackages = [ plasmaMobile ];
    };

    environment.systemPackages = with pkgs.kdePackages; [
      bluez-qt # QML org.kde.bluezqt, requis par BluetoothInfo du shell mobile
      plasmaMobile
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
