{ pkgs }:

let
  # Onyx's upstream package defines a desktop item but doesn't install it.
  onyxDesktop = pkgs.makeDesktopItem {
    name = "onyx";
    desktopName = "Onyx";
    genericName = "App for Claude Bernard University";
    icon = "onyx";
    exec = "Onyx";
    categories = [
      "Education"
      "Office"
    ];
    startupWMClass = "Onyx";
  };
in
pkgs.symlinkJoin {
  name = "c1s-mobile-app-launchers";
  paths = with pkgs; [
    fluffychat
    element-desktop
    onyx
    onyxDesktop
  ];
  nativeBuildInputs = [ pkgs.makeWrapper ];
  postBuild = ''
    # FluffyChat draws a GTK3 header bar on Wayland unless GTK_CSD is set to
    # something other than 1 (upstream's own switch in linux/my_application.cc):
    # without it the window gets no extra title bar under Plasma Mobile or Phosh.
    rm "$out/bin/fluffychat"
    makeWrapper ${pkgs.fluffychat}/bin/fluffychat "$out/bin/fluffychat" --set GTK_CSD 0

    mobileDesktop() {
      local file="$out/share/applications/$1" program="$2"
      local source="$(readlink -f "$file")"
      rm "$file"
      sed \
        -e "s|^Exec=$program|Exec=$out/bin/$program|" \
        -e '/^X-Purism-FormFactor=/d' \
        -e '/^\[Desktop Entry\]$/a X-Purism-FormFactor=Workstation;Mobile;' \
        "$source" > "$file"
    }

    mobileDesktop Fluffychat.desktop fluffychat
    mobileDesktop element-desktop.desktop element-desktop
    mobileDesktop onyx.desktop Onyx
  '';
}
