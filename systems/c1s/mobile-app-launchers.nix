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
    # Work around Panfrost for these Flutter apps only. Pass
    # LIBGL_ALWAYS_SOFTWARE=0 to test the GPU again.
    wrapProgram "$out/bin/fluffychat" --set-default LIBGL_ALWAYS_SOFTWARE 1
    wrapProgram "$out/bin/Onyx" --set-default LIBGL_ALWAYS_SOFTWARE 1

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
