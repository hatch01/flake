{ pkgs }:
# A web site as an app: a menu entry that opens it in its own Firefox window
# and profile, so that its login stays and it runs beside the ordinary
# Firefox. Not in kiosk mode (on the phone Firefox's bar still came back over
# the full screen page, and the shell's home gesture got harder to reach): an
# ordinary window whose tab strip and address bar the profile's userChrome.css
# hides. Usage:
#
#   mkFirefoxWebApp {
#     name = "home-assistant";          # profile and desktop file name
#     desktopName = "Home Assistant";
#     url = "https://home.example.org";
#     icon = ./ha.png;  # a PNG (path or fetchurl), or an icon theme name
#   }
{
  name,
  desktopName,
  url,
  icon ? "applications-internet",
  comment ? desktopName,
  categories ? [ "Network" ],
}:
let
  # Wayland app_id / WM_CLASS of the window, matched by StartupWMClass so the
  # shell ties the window to this launcher rather than to Firefox.
  appId = "webapp-${name}";
  iconFile = !builtins.isString icon;
  iconName = if iconFile then appId else icon;

  userJs = pkgs.writeText "user.js" ''
    user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);
  '';
  userChrome = pkgs.writeText "userChrome.css" ''
    #TabsToolbar, #nav-bar, #PersonalToolbar, #titlebar {
      visibility: collapse !important;
    }
  '';

  launcher = pkgs.writeShellScriptBin appId ''
    profile="''${XDG_DATA_HOME:-$HOME/.local/share}/firefox-webapps/${name}"
    ${pkgs.coreutils}/bin/mkdir -p "$profile/chrome"
    ${pkgs.coreutils}/bin/cp -f ${userJs} "$profile/user.js"
    ${pkgs.coreutils}/bin/cp -f ${userChrome} "$profile/chrome/userChrome.css"
    exec ${pkgs.firefox-mobile}/bin/firefox \
      --profile "$profile" --new-instance --name ${appId} ${pkgs.lib.escapeShellArg url}
  '';

  desktopItem = pkgs.makeDesktopItem {
    name = appId;
    inherit desktopName comment categories;
    exec = "${launcher}/bin/${appId}";
    icon = iconName;
    startupWMClass = appId;
    extraConfig."X-Purism-FormFactor" = "Workstation;Mobile;";
  };
in
pkgs.symlinkJoin {
  name = appId;
  paths = [
    launcher
    desktopItem
  ];
  postBuild = pkgs.lib.optionalString iconFile ''
    install -Dm644 ${icon} $out/share/icons/hicolor/256x256/apps/${appId}.png
  '';
}
