#
# This file represents safe opinionated defaults for a basic Phosh system.
#
# NOTE: this file and any it imports **have** to be safe to import from
#       an end-user's config.
#
{
  config,
  lib,
  pkgs,
  options,
  ...
}:

{
  mobile.beautification = {
    silentBoot = lib.mkDefault true;
    splash = lib.mkDefault true;
  };

  services.desktopManager.phosh = {
    enable = true;
    group = "users";
  };

  # Under Plasma Mobile, plasma-dialer answers calls: the GNOME Calls daemon
  # (autostarted by programs.calls) rang and picked up alongside it.
  programs.calls.enable = config.c1s.desktop != "plasma-mobile";

  # Megapixels has no configuration for the c1s cameras: Snapshot replaces it.
  environment.systemPackages = lib.optionals (config.c1s.desktop != "plasma-mobile") (
    with pkgs;
    [
      epiphany # Web browser
      gnome-console # Terminal
    ]
  );

  hardware.sensor.iio.enable = true;

  assertions = [
    {
      assertion = options.services.desktopManager.phosh.user.isDefined;
      message = ''
        `services.desktopManager.phosh.user` not set.
          When importing the phosh configuration in your system, you need to set `services.desktopManager.phosh.user` to the username of the session user.
      '';
    }
  ];
}
