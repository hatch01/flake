{
  config,
  lib,
  pkgs,
  username,
  ...
}:
# Cutie Shell as a c1s desktop. cutie-wlc is its own compositor on
# eglfs/KMS with evdev input, the way Droidian's cutie-shell.service runs it
# off hybris; greetd logs the user in straight to it. cutie-wlc then starts
# cutie-home, cutie-launcher, cutie-panel, cutie-keyboard and feedbackd.
let
  cutie = pkgs.callPackage ./package.nix { };
  session = pkgs.writeShellScript "cutie-session" ''
    export XDG_CURRENT_DESKTOP=Cutie
    export QT_QPA_PLATFORM=eglfs
    export QT_QPA_EGLFS_DISABLE_INPUT=1
    export QT_QPA_GENERIC_PLUGINS=evdevkeyboard,evdevmouse:grab=1,evdevtouch,evdevtablet
    export QT_MEDIA_BACKEND=ffmpeg
    # cutie-shell-config-mobile, with Droidian's phone scale
    export CUTIE_MOBILE=1
    export CUTIE_DEFAULT_MODE=mobile
    export QT_ENABLE_HIGHDPI_SCALING=0
    export QT_SCALE_FACTOR=3
    exec ${pkgs.dbus}/bin/dbus-run-session -- ${cutie.cutie-shell}/bin/cutie-wlc
  '';
in
{
  config = lib.mkIf (config.c1s.desktop == "cutie") {
    services.desktopManager.phosh.enable = lib.mkForce false;

    services.greetd = {
      enable = true;
      settings.initial_session = {
        command = "${session}";
        user = username;
      };
      settings.default_session.command = "${pkgs.tuigreet}/bin/tuigreet --cmd ${session}";
    };

    environment.systemPackages = [ cutie.cutie-shell ];
    # eglfs takes the DRM device and evdev reads /dev/input itself
    users.users.${username}.extraGroups = [
      "input"
      "video"
    ];

    programs.feedbackd.enable = true;
    # The power key is cutie-wlc's (cutie-shell-config's logind drop-in)
    services.logind.settings.Login.HandlePowerKey = lib.mkForce "ignore";
    fonts.packages = [ pkgs.lato ];
    xdg.portal = {
      enable = true;
      extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
      config.common.default = "*";
    };
  };
}
