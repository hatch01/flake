{
  config,
  lib,
  pkgs,
  username,
  ...
}:
# Sxmo (sway flavour) as a c1s desktop: greetd logs the user straight into
# sxmo-session; superd, doas, udev rules, polkit and CAP_WAKE_ALARM as
# postmarketOS sets them up.
let
  sxmo = pkgs.callPackage ./package.nix { };
in
{
  config = lib.mkIf (config.c1s.desktop == "sxmo") {
    services.desktopManager.phosh.enable = lib.mkForce false;

    services.greetd = {
      enable = true;
      settings = {
        initial_session = {
          command = "${sxmo}/bin/sxmo-session";
          user = username;
        };
        default_session.command = "${pkgs.tuigreet}/bin/tuigreet --cmd ${sxmo}/bin/sxmo-session";
      };
    };
    services.displayManager.sessionPackages = [ sxmo ];

    programs.sway = {
      enable = true;
      wrapperFeatures.gtk = true;
    };

    environment.systemPackages = [ sxmo ];
    # sxmo_init.sh sources /etc/profile.d/sxmo_init.sh by its absolute path
    environment.etc."profile.d/sxmo_init.sh".source = "${sxmo}/etc/profile.d/sxmo_init.sh";

    services.udev.packages = [ sxmo ];
    hardware.sensor.iio.enable = true;
    security.polkit.extraConfig = builtins.readFile "${sxmo.src}/configs/polkit/01-sensor-claim.rules";

    # Sxmo runs privileged actions (wake locks, poweroff, wifi toggle) with doas
    security.doas = {
      enable = true;
      extraConfig = builtins.readFile "${sxmo.src}/configs/doas/50-sxmo.conf";
    };

    security.wrappers.sxmo_sleep = {
      source = "${sxmo}/bin/sxmo_sleep";
      capabilities = "cap_wake_alarm+ep";
      owner = "root";
      group = "root";
    };

    # The status bar and menus use Nerd Font glyphs
    fonts.packages = [ pkgs.nerd-fonts.symbols-only ];
  };
}
