{
  lib,
  stdenv,
  fetchFromSourcehut,
  makeWrapper,
  scdoc,
  pkgs,
}:
# Sxmo (Simple X Mobile), its sway flavour ("swmo") only: shell scripts and
# hooks around sway, bemenu, wvkbd, lisgd and superd. Started from
# bin/sxmo-session, which puts every tool the scripts call on PATH.
let
  runtimeDeps = with pkgs; [
    # sway session
    sway
    swayidle
    bemenu
    wvkbd
    foot
    mako
    wob
    lisgd
    superd
    grim
    slurp
    wl-clipboard
    proycon-wayout
    # phone, audio, sensors
    modemmanager
    networkmanager
    callaudiod
    mnc
    pamixer
    playerctl
    brightnessctl
    alsa-utils
    pulseaudio # pactl
    # the scripts' toolbox
    coreutils
    findutils
    gnused
    gnugrep
    gawk
    util-linux
    procps
    psmisc
    inotify-tools
    gojq
    jq
    bc
    lsof
    file
    curl
    libnotify
    xdg-user-dirs
    xdg-utils
    dbus
    doas
    sfeed
    mpv
    mediainfo
    busybox
  ];
in
stdenv.mkDerivation (finalAttrs: {
  pname = "sxmo-utils";
  version = "1.18.1";

  src = fetchFromSourcehut {
    owner = "~mil";
    repo = "sxmo-utils";
    rev = finalAttrs.version;
    hash = "sha256-ioGVYZq7i661L5PazmlrG00MktbEHwXjbS8qBUroWEA=";
  };

  nativeBuildInputs = [
    makeWrapper
    scdoc
  ];

  postPatch = ''
    # Everything is reached through PATH (bin/sxmo-session).
    find . -type f -exec sed -E -i 's|/usr/bin/||g' {} +
    # NixOS gives sxmo_sleep CAP_WAKE_ALARM with a security wrapper.
    sed -i '/setcap /d' Makefile
    substituteInPlace configs/udev/90-sxmo.rules \
      --replace-quiet /bin/chgrp ${pkgs.coreutils}/bin/chgrp \
      --replace-quiet /bin/chmod ${pkgs.coreutils}/bin/chmod
  '';

  makeFlags = [
    "PREFIX=$(out)"
    "SYSCONFDIR=$(out)/etc"
    "SERVICEDIR=$(out)/share/superd/services"
  ];

  installTargets = [
    "install-sway"
    "install-scripts"
    "install-docs"
  ];

  postInstall = ''
    makeWrapper $out/bin/sxmo_swayinit.sh $out/bin/sxmo-session \
      --prefix PATH : $out/bin:${lib.makeBinPath runtimeDeps}
    substituteInPlace $out/share/wayland-sessions/swmo.desktop \
      --replace-fail "Exec=sxmo_swayinit.sh" "Exec=$out/bin/sxmo-session"
  '';

  passthru.providedSessions = [ "swmo" ];

  meta = {
    description = "Simple X Mobile: a minimalist mobile environment on sway";
    homepage = "https://sxmo.org";
    license = lib.licenses.agpl3Only;
    platforms = lib.platforms.linux;
    mainProgram = "sxmo-session";
  };
})
