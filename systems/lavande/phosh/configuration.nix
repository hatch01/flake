{
  config,
  lib,
  pkgs,
  username,
  ...
}:

let
  defaultUserName = username;
in
{
  imports = [
    ./phosh.nix
    ../common-configuration.nix
  ];

  config = {
    users.users."${defaultUserName}" = {
      isNormalUser = true;
      password = "1234";
      extraGroups = [
        "dialout"
        "feedbackd"
        "networkmanager"
        "video"
        "wheel"
      ];
    };

    services.desktopManager.phosh = {
      user = defaultUserName;
    };
  };
}
