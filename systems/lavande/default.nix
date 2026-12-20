{
  config,
  inputs,
  lib,
  pkgs,
  mkSecrets,
  username,
  base_domain_name,
  ...
}:

let
  inherit (inputs) vibeos-nix;
  vibeosNix = vibeos-nix;
  # VibeOS (GNOME 51) : module + overlay mutter, épinglés par le flake
  # (github.com/pulpoff/vibeos, miroir forge.onyx.ovh/eymeric/vibeos-nix).
  mobileAppLaunchers = import ./mobile-app-launchers.nix { inherit pkgs; };

  # Caméras c1s (Exynos 990 CSIS + S5K3J1 / S5K2LA / S5KGW2 / S5K2LD) via pipeline simple + SoftISP de libcamera
  libcameraC1s = pkgs.libcamera.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      ./libcamera-exynos990-csis.patch
      # Plasma Camera aborted in the SoftISP IPA when switching cameras.
      ./libcamera-softisp-stats-race.patch
      # Contrast detect autofocus for the SoftISP (none upstream in 0.8): a
      # sharpness measure in the CPU statistics, an Af algorithm in the IPA
      # and the lens plumbing to the simple pipeline (after pocket-debs).
      ./libcamera-softisp-autofocus.patch
      # pocket-debs: the GPU debayer took its statistics over the top left
      # corner of the frame (output size), not the part it shows: exposure,
      # white balance and the autofocus followed that corner.
      ./libcamera-debayer-egl-stats-window.patch
      # The GPU debayer took the Bayer phase from center.zw and the texel
      # from center.y; when scaling (2016x1134 -> 1920x1080) they disagreed
      # on fixed rows (323, 803): one magenta or blue line across photos.
      ./libcamera-debayer-egl-phase-from-texel.patch
    ];
  });

  pipewireC1s = pkgs.pipewire.override {
    libcamera = libcameraC1s;
  };

  # Client Vélo'v Lyon 100 % libre / sans GMS (https://forge.onyx.ovh/eymeric/openvelov)
  openvelovSrc = builtins.fetchTarball {
    url = "https://forge.onyx.ovh/eymeric/openvelov/archive/88c6778733d3a6251b997385776725f7e821f3c2.tar.gz";
    sha256 = "sha256:bIUtogEdUBqil7UEmh8T+hci6SiHJpERtUHNFIPyBS0=";
  };

  openvelov = pkgs.flutter.buildFlutterApplication {
    pname = "openvelov";
    version = "1.0.0";

    src = openvelovSrc;

    postUnpack = ''
      sourceRoot="$sourceRoot/app"
    '';

    autoPubspecLock = pkgs.runCommand "openvelov-pubspec.lock" { } ''
      sed 's|\.\./packages/cyclocity_api|packages/cyclocity_api|g' ${openvelovSrc}/app/pubspec.lock > $out
    '';

    gitHashes = {
      geolocator_android = "sha256-cZ1VncTo83/KEmn6ow5YlO7NxfhwhR+lY8m9CAAXLco=";
    };

    nativeBuildInputs = [ pkgs.copyDesktopItems ];
    desktopItems = [
      (pkgs.makeDesktopItem {
        name = "openvelov";
        desktopName = "OpenVélo'v";
        genericName = "Bike-sharing client";
        comment = "Open-source, 100% GMS-free client for Lyon's Vélo'v network";
        exec = "openvelov";
        icon = "openvelov";
        categories = [
          "Utility"
          "Maps"
        ];
        startupWMClass = "com.openvelov.openvelov";
        extraConfig = {
          "X-Purism-FormFactor" = "Workstation;Mobile;";
        };
      })
    ];

    postInstall = ''
      install -Dm644 assets/icon.png $out/share/icons/hicolor/512x512/apps/openvelov.png
    '';

    meta = with lib; {
      description = "Open-source, 100% GMS-free client for Lyon's Vélo'v bike-sharing network";
      homepage = "https://forge.onyx.ovh/eymeric/openvelov";
      license = licenses.gpl3Plus;
      mainProgram = "openvelov";
      platforms = platforms.linux;
    };
  };

  # NixOS writes `file-db:` lines in /etc/dconf/profile/user, which the
  # `gsettings` Dart package (pulled in by geolocator_linux) cannot parse:
  # it throws "Unknown DConf source" and crashes at startup. Wrap the app to
  # use a minimal profile (installed via environment.etc) instead.
  openvelovWrapped = pkgs.symlinkJoin {
    name = "openvelov";
    paths = [ openvelov ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/openvelov \
        --set DCONF_PROFILE /etc/dconf/profile/openvelov
    '';
  };

  # Applications recommandées Phosh absentes de nixpkgs (World/Phosh)
  phoshTour = pkgs.stdenv.mkDerivation {
    pname = "phosh-tour";
    version = "0.59.0";

    src = pkgs.fetchFromGitLab {
      domain = "gitlab.gnome.org";
      group = "World";
      owner = "Phosh";
      repo = "phosh-tour";
      rev = "v0.59.0";
      hash = "sha256-RIRyDfK0ieiyt9GNoATfjNBCqTXnttYleioQ5tHYb4Y=";
    };

    nativeBuildInputs = with pkgs; [
      meson
      ninja
      pkg-config
      gettext
      desktop-file-utils
      glib
      gtk4
      wrapGAppsHook4
    ];

    buildInputs = with pkgs; [
      glib
      gtk4
      libadwaita
      gmobile
    ];

    mesonFlags = [
      "-Dbrand=Phosh"
      "-Dvendor=Mobile${builtins.fromJSON ''"\u00a0"''}NixOS"
    ];

    # Disponible dans la grille d'apps sans se lancer automatiquement à chaque connexion
    postInstall = ''
      rm -rf $out/etc/xdg/autostart $out/lib/systemd/user
    '';
  };

  pfsOpen = pkgs.stdenv.mkDerivation (finalAttrs: {
    pname = "pfs-open";
    version = "0.2.1";

    src = pkgs.fetchFromGitLab {
      domain = "gitlab.gnome.org";
      group = "World";
      owner = "Phosh";
      repo = "pfs";
      rev = "v0.2.1";
      hash = "sha256-d1c/MEL+uwL0PRurtVS/8hlo7a4eqcFYwekGPJU74Lc=";
    };

    cargoDeps = pkgs.rustPlatform.fetchCargoVendor {
      inherit (finalAttrs) pname version src;
      hash = "sha256-ISDPLdElUxKC6hwaODX/NpX6SbYLKpNAWn2WX5BZpJ4=";
    };

    nativeBuildInputs = with pkgs; [
      meson
      ninja
      pkg-config
      gettext
      desktop-file-utils
      glib
      gtk4
      wrapGAppsHook4
      cargo
      rustc
      rustPlatform.cargoSetupHook
    ];

    buildInputs = with pkgs; [
      glib
      gtk4
      libadwaita
    ];

    mesonFlags = [
      "-Dexamples=true"
      "-Dshared-lib=false"
    ];

    postPatch = ''
      substituteInPlace src/meson.build \
        --replace-fail "cargo_env = ['CARGO_HOME=' + meson.project_build_root() / 'cargo-home']" "cargo_env = []" \
        --replace-fail "build_by_default: true," "build_by_default: false,"

      cat > src/examples/meson.build <<'EOF'
      if not get_option('examples')
        subdir_done()
      endif
      subdir('open')
      EOF

      substituteInPlace src/examples/open/meson.build \
        --replace-fail "'build'," "'build', '--bin', 'pfs-open', '--offline'," \
        --replace-fail "install_dir: get_option('bindir')," "install_dir: get_option('bindir'), depends: compiled_resources,"
    '';

    # Retirer la démo et le service D-Bus FileManager1 (déjà assuré par Nautilus/Portfolio)
    postInstall = ''
      rm -f $out/share/applications/mobi.phosh.FileSelectorDemo.desktop \
            $out/share/icons/hicolor/scalable/apps/mobi.phosh.FileSelectorDemo.svg
      rm -rf $out/share/dbus-1 $out/lib/systemd
    '';
  });

  c1sApplyDesktop = pkgs.writeShellScript "c1s-apply-desktop" ''
    set -eu

    switch_bin="$1"
    desktop="$2"
    systemctl=${pkgs.systemd}/bin/systemctl

    # switch-to-configuration does not restart the display manager (SDDM,
    # greetd or phosh): stop the running one and the user's graphical
    # session first (Phosh's gnome-session aborts at login while Plasma's
    # target is still up), then start the new configuration's.
    if [ "$(${pkgs.coreutils}/bin/cat /etc/c1s-desktop 2>/dev/null)" != "$desktop" ]; then
      for unit in display-manager.service greetd.service phosh.service; do
        if "$systemctl" is-active --quiet "$unit"; then
          "$systemctl" stop "$unit"
        fi
      done
      if "$systemctl" --user --machine=${username}@.host is-active --quiet graphical-session.target; then
        "$systemctl" --user --machine=${username}@.host stop graphical-session.target
      fi
    fi

    "$switch_bin" switch
    # greetd runs its autologin session only once per boot otherwise
    ${pkgs.coreutils}/bin/rm -f /run/greetd.run
    for unit in display-manager.service greetd.service phosh.service; do
      if "$systemctl" cat "$unit" >/dev/null 2>&1 && ! "$systemctl" is-active --quiet "$unit"; then
        "$systemctl" start "$unit" || true
      fi
    done
  '';

  # Helper de bascule de DE (utilisé par les alias phosh/gnome/lomiri/plasma/vibeos/de)
  c1sSwitchDe = pkgs.writeShellScriptBin "c1s-switch-de" ''
    set -euo pipefail

    PROFILE="/nix/var/nix/profiles/system"
    SPEC_DIR="$PROFILE/specialisation"
    TARGET="''${1:-list}"
    MODE="''${2:-}"
    DEFAULT_DE=phosh
    if [ -x "$SPEC_DIR/phosh/bin/switch-to-configuration" ]; then
      DEFAULT_DE=plasma-mobile
    fi

    # Each configuration writes its c1s.desktop to /etc/c1s-desktop.
    detect_active() {
      ${pkgs.coreutils}/bin/cat /etc/c1s-desktop 2>/dev/null || echo inconnu
    }

    list_des() {
      echo "DE actif : $(detect_active)"
      echo "Disponibles :"
      echo "  - $DEFAULT_DE (profil par défaut)"
      if [ -d "$SPEC_DIR" ]; then
        for d in "$SPEC_DIR"/*; do
          [ -d "$d" ] || continue
          echo "  - $(${pkgs.coreutils}/bin/basename "$d")"
        done
      fi
    }

    case "$TARGET" in
      ""|list|-l|--list|-h|--help)
        list_des
        exit 0
        ;;
      plasma)
        LABEL="plasma-mobile"
        ;;
      *)
        LABEL="$TARGET"
        ;;
    esac
    if [ "$LABEL" = "$DEFAULT_DE" ]; then
      SWITCH_BIN="$PROFILE/bin/switch-to-configuration"
    else
      SWITCH_BIN="$SPEC_DIR/$LABEL/bin/switch-to-configuration"
    fi

    if [ ! -x "$SWITCH_BIN" ]; then
      echo "Spécialisation '$LABEL' absente du profil actuel ($SWITCH_BIN)." >&2
      list_des >&2
      exit 1
    fi

    # Déterminer le mode avant sudo (sudo nettoie SSH_CONNECTION) :
    # - en SSH : --wait --pipe pour voir la sortie en direct
    # - sur le téléphone : --no-block pour détacher du cgroup du terminal avant arrêt du DE
    if [ -z "$MODE" ]; then
      if [ -n "''${SSH_CONNECTION:-}" ]; then
        MODE="--wait"
      else
        MODE="--no-block"
      fi
    fi

    if [ "$(${pkgs.coreutils}/bin/id -u)" -ne 0 ]; then
      SELF="$(${pkgs.coreutils}/bin/readlink -f "$0")"
      exec /run/wrappers/bin/sudo "$SELF" "$LABEL" "$MODE"
    fi

    echo "Bascule vers $LABEL..."
    UNIT="c1s-switch-de-$LABEL-$$"
    if [ "$MODE" = "--wait" ]; then
      exec ${pkgs.systemd}/bin/systemd-run --wait --pipe --collect --unit="$UNIT" ${c1sApplyDesktop} "$SWITCH_BIN" "$LABEL"
    else
      exec ${pkgs.systemd}/bin/systemd-run --no-block --collect --unit="$UNIT" ${c1sApplyDesktop} "$SWITCH_BIN" "$LABEL"
    fi
  '';
  # Sites web en applis : Firefox en mode kiosque, un profil par site
  mkFirefoxWebApp = import ./firefox-webapp.nix { inherit pkgs; };

  # Front end graphique de c1s-switch-de, avec son entrée de menu
  c1sDesktopSwitcher = pkgs.stdenvNoCC.mkDerivation {
    pname = "c1s-desktop-switcher";
    version = "0.1.0";
    dontUnpack = true;
    nativeBuildInputs = with pkgs; [
      wrapGAppsHook4
      gobject-introspection
      copyDesktopItems
    ];
    buildInputs = with pkgs; [
      gtk4
      libadwaita
    ];
    desktopItems = [
      (pkgs.makeDesktopItem {
        name = "c1s-desktop-switcher";
        desktopName = "Changer de bureau";
        genericName = "Environnement de bureau";
        comment = "Basculer entre Plasma Mobile, Phosh et VibeOS";
        exec = "c1s-desktop-switcher";
        icon = "preferences-desktop";
        categories = [
          "Settings"
          "System"
        ];
        keywords = [
          "bureau"
          "session"
          "plasma"
          "phosh"
          "gnome"
          "vibeos"
        ];
        extraConfig."X-Purism-FormFactor" = "Workstation;Mobile;";
      })
    ];
    installPhase = ''
      runHook preInstall
      install -Dm755 ${./c1s-desktop-switcher.py} $out/bin/c1s-desktop-switcher
      substituteInPlace $out/bin/c1s-desktop-switcher \
        --replace-fail "#!/usr/bin/env python3" "#!${
          pkgs.python3.withPackages (p: [ p.pygobject3 ])
        }/bin/python3" \
        --replace-fail 'SWITCH = "c1s-switch-de"' 'SWITCH = "${c1sSwitchDe}/bin/c1s-switch-de"'
      runHook postInstall
    '';
  };
in
{
  imports = [
    ./phosh/configuration.nix
    ./plasma-mobile.nix
    ./power-monitoring.nix
    ./sleep.nix
    ./ntfy-client.nix
    ./shells/sxmo/module.nix
    ./shells/cutie/module.nix
  ];

  # Lu par c1s-switch-de pour savoir quel bureau tourne
  environment.etc."c1s-desktop".text = config.c1s.desktop;

  # libcamera patchée pour les caméras c1s, aussi pour plasma-mobile.nix (Plasma Camera)
  _module.args.libcameraC1s = libcameraC1s;

  hardware.bluetooth.enable = true;

  # GNOME Calendar/Contacts keep their calendars in evolution-data-server,
  # which Plasma does not start: without it "add a calendar" did nothing.
  # Online Accounts for the Nextcloud CalDAV/CardDAV account.
  services.gnome.evolution-data-server.enable = true;
  services.gnome.gnome-online-accounts.enable = true;

  # Watchdog matériel (S3C2410, /dev/watchdog0) nourri par systemd : un gel
  # complet (bus figé par un test caméra, etc.) redémarre le téléphone tout seul
  # au lieu de le laisser écran noir jusqu'à Power + Volume bas.
  systemd.settings.Manager.RuntimeWatchdogSec = "30s";
  # Mais pas de watchdog *par service* : au réveil d'une veille s2idle de plus
  # de 3 min, PID 1 voit l'échéance WatchdogSec=3min dépassée avant que le
  # démon ait pu le nourrir et le tue (SIGABRT). Le 16-12 il a tué journald,
  # udevd, networkd, resolved, oomd, timesyncd et logind : la session Plasma a
  # perdu son siège et le téléphone ne rallumait plus l'écran (reboot forcé).
  # `systemctl service-watchdogs no` au boot ne suffisait pas : chaque
  # déploiement fait un daemon-reexec de PID 1, qui remet les watchdogs. Après
  # le déploiement du 18-12, la première veille de la nuit (00:09, 19-12) a fait
  # tuer journald, logind, oomd… ; drkonqi a planté en boucle (~600 cœurs
  # jusqu'au matin) et le téléphone était figé à 09:13. Un drop-in commun à
  # tous les services (service.d) survit aux reexec.
  systemd.packages = [
    pkgs.bazaar # boutique Flatpak (plus bas)
    (pkgs.writeTextDir "lib/systemd/system/service.d/10-c1s-no-watchdog.conf" ''
      [Service]
      WatchdogSec=0
    '')
  ];

  # GNOME Calls n'est pas dans les caches pour aarch64 et ses tests lancent
  # bwrap, qui ne peut pas créer de namespaces dans le sandbox de build
  # (aarch64 émulé) : « Creating new namespace failed » au checkPhase.
  nixpkgs.overlays = [
    (_final: prev: {
      calls = prev.calls.overrideAttrs { doCheck = false; };
    })
  ];

  # Le téléphone hérite de configs/desktop.nix, en désactivant les composants
  # lourds ou liés aux secrets des PC (SMTP, GitHub). Il garde les réseaux
  # Wi-Fi connus (configs/wifi.nix, eduroam compris).
  # post-quantum identity, as on the other hosts (secrets/agenix-rules.nix)
  age.identityPaths = [ "/etc/age/key" ];
  age.secrets = lib.mkForce (
    mkSecrets (
      {
        rootPassword = { };
        # Known Wi-Fi networks of configs/wifi.nix (eduroam login included)
        "desktop/wifi".root = true;
        # PIN1 of the SIM: s5123-cpd enters it itself when the modem asks for it
        simPin.path = "/var/lib/s5123/sim-pin";
      }
      # ntfy access token for ntfy-client.nix, once the user has created it
      // lib.optionalAttrs (builtins.pathExists ../../secrets/lavande/ntfyToken.age) {
        ntfyToken.owner = username;
      }
    )
  );
  programs.msmtp.enable = false;
  # Pas de zone de notification dans Plasma Mobile : ktailctl la remplace.
  hm.services.tailscale-systray.enable = false;
  programs.firefox.enable = lib.mkForce false;
  programs.nix-ld.enable = lib.mkForce false;
  plasma.enable = lib.mkForce false;
  keepassxc.enable = lib.mkForce false;
  gaming.enable = lib.mkForce false;
  multimedia.enable = lib.mkForce false;
  multimedia.audio.enable = lib.mkForce false;
  multimedia.editing.enable = lib.mkForce false;
  vm.enable = lib.mkForce false;
  dev.enable = lib.mkForce false;
  dev.androidtools.enable = lib.mkForce false;
  vscode.enable = lib.mkForce false;
  libreoffice.enable = lib.mkForce false;
  onlyofficeDesktopEditor.enable = lib.mkForce false;
  ghostwriter.enable = lib.mkForce false;
  homebank.enable = lib.mkForce false;
  container.enable = lib.mkForce false;
  container.distrobox.enable = lib.mkForce false;
  yazi.enable = lib.mkForce false;
  # Beszel agent on (port 45876, over Tailscale); no SMART on UFS.
  services.beszel.agent.smartmon.enable = lib.mkForce false;
  # Désactivé tant que lavande n'est pas sur main (pas de build prêt).
  # Le jour où il est activé : seulement en charge et hors données mobiles
  # (Wi-Fi non limité).
  comin.enable = lib.mkForce false;
  comin.unmeteredOnly = true;
  comin.chargingOnly = true;
  services.kmscon.enable = lib.mkForce false;
  services.bootvine.enable = lib.mkForce false;
  # Disable adbd composite gadget so RNDIS USB networking works cleanly
  mobile.adbd.enable = lib.mkForce false;

  # USB RNDIS networking + DHCP in stage-1 (phone = 172.16.42.1)
  mobile.boot.stage-1.networking.enable = true;

  # Stage-2 SSH over USB-C (auto DHCP server for PC on usb0/rndis0)
  services.openssh = {
    enable = true;
    settings.PermitRootLogin = "prohibit-password";
  };

  users.users.root.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIG+QyzHE8xVIWrDHZTf0M8mmFNC1tcbIOt+PafD8H4S7 @ssh.txt"
  ];

  networking.networkmanager = {
    enable = true;
    unmanaged = [
      "usb0"
      "rndis0"
    ];
  };
  systemd.network.enable = true;
  systemd.network.networks."10-usb-gadget" = {
    matchConfig.Name = "usb* rndis*";
    address = [ "172.16.42.1/24" ];
    networkConfig = {
      DHCPServer = true;
      ConfigureWithoutCarrier = true;
    };
    dhcpServerConfig = {
      PoolOffset = 1;
      PoolSize = 10;
      EmitRouter = false;
      EmitDNS = false;
    };
  };
  networking.firewall.allowedTCPPorts = [ 22 ];
  networking.firewall.allowedUDPPorts = [ 67 ];

  # French localization (UI, timezone, console & on-screen keyboard)
  time.timeZone = "Europe/Paris";
  i18n.defaultLocale = "fr_FR.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "fr_FR.UTF-8";
    LC_IDENTIFICATION = "fr_FR.UTF-8";
    LC_MEASUREMENT = "fr_FR.UTF-8";
    LC_MONETARY = "fr_FR.UTF-8";
    LC_NAME = "fr_FR.UTF-8";
    LC_NUMERIC = "fr_FR.UTF-8";
    LC_PAPER = "fr_FR.UTF-8";
    LC_TELEPHONE = "fr_FR.UTF-8";
    LC_TIME = "fr_FR.UTF-8";
  };
  console.keyMap = "fr";
  services.xserver.xkb.layout = "fr";
  programs.dconf.profiles.user.databases = [
    {
      settings."org/gnome/desktop/input-sources" = {
        sources = [
          (lib.gvariant.mkTuple [
            "xkb"
            "fr"
          ])
        ];
      };
    }
  ];

  # Minimal dconf profile for the Dart `gsettings` client used by openvelov
  # (via geolocator_linux): it cannot parse the `file-db:` lines of the
  # default NixOS profile and crashes at startup. Must go through
  # programs.dconf.profiles: /etc/dconf is a single generated symlink, so
  # environment.etc."dconf/..." entries collide with it.
  programs.dconf.profiles.openvelov = { };

  # Recommended for Mali-G77 Panfrost on Exynos 990 + Electron Wayland (Element)
  # + input: the in-call volume keys (exynos-callaudiod reads gpio-keys)
  # + c1s-gnss: access to /run/c1s-gnss/nmea.sock for c1s-hwtest on-demand GPS check
  # uid 1000 is assumed by the device module (/run/user/1000/bus).
  users.users.${username} = {
    uid = 1000;
    extraGroups = [
      "render"
      "input"
      "c1s-gnss"
    ];
  };
  environment.variables = {
    PAN_MESA_DEBUG = "noafbc";
    NIXOS_OZONE_WL = "1";
    MOZ_USE_XINPUT2 = "1"; # Défilement tactile & pinch-to-zoom Wayland dans Firefox
    LIBCAMERA_IPA_CONFIG_PATH = "/etc/libcamera/ipa";
  };

  # chatty-0.8.9 pulls in libcmatrix -> olm-3.2.16 (we only use chatty for SMS/MMS; Matrix uses Element)
  nixpkgs.config.permittedInsecurePackages = [ "olm-3.2.16" ];

  # PipeWire + WirePlumber chargent libspa-libcamera depuis services.pipewire.package
  services.pipewire.package = lib.mkForce pipewireC1s;
  systemd.user.services.wireplumber.environment = {
    SPA_PLUGIN_DIR = "${pipewireC1s}/lib/spa-0.2";
    LIBCAMERA_IPA_CONFIG_PATH = "/etc/libcamera/ipa";
  };
  # Bluetooth A2DP en SBC/SBC-XQ plutôt qu'AAC : l'encodeur AAC tourne dans
  # le data-loop de WirePlumber à ~11 % d'un cœur pendant toute la lecture
  # (mesuré 19-12, casque Sony WH-CH710N) ; SBC coûte ~15× moins.
  services.pipewire.wireplumber.extraConfig."51-c1s-bluez-codecs" = {
    "monitor.bluez.properties" = {
      "bluez5.enable-sbc-xq" = true;
      "bluez5.codecs" = [
        "sbc_xq"
        "sbc"
        "msbc"
        "cvsd"
      ];
    };
  };
  environment.etc."libcamera/ipa/softisp/s5k3j1.yaml".source = ./s5k3j1.yaml;
  environment.etc."libcamera/ipa/softisp/s5k2la.yaml".source = ./s5k2la.yaml;
  environment.etc."libcamera/ipa/softisp/s5kgw2.yaml".source = ./s5kgw2.yaml;
  environment.etc."libcamera/ipa/softisp/s5k2ld.yaml".source = ./s5k2ld.yaml;

  # Partage de fichiers / intégration LAN (avec règles pare-feu associées)
  programs.localsend = {
    enable = true; # LocalSend (AirDrop multiplateforme, port 53317)
    openFirewall = true;
  };
  programs.kdeconnect = {
    enable = true; # Ouvre les ports 1714-1764 TCP/UDP
    # KDE Connect sous Plasma, Valent (client GTK4/Libadwaita) sous Phosh et VibeOS
    package = lib.mkDefault (
      if config.c1s.desktop == "plasma-mobile" then pkgs.kdePackages.kdeconnect-kde else pkgs.valent
    );
  };

  # Flatpak + dépôt Flathub + unité D-Bus/systemd pour Bazaar (boutique d'apps Phosh)
  services.flatpak.enable = true;
  systemd.services.flatpak-flathub-remote = {
    description = "Configure Flathub remote for Flatpak";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    path = [ pkgs.flatpak ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      if ! flatpak remotes --system --columns=name | grep -qx flathub; then
        flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo || true
      fi
    '';
  };

  # Bascule rapide de DE depuis un terminal du téléphone (sans mot de passe sudo)
  # ou en SSH via les alias `phosh`, `gnome`, `lomiri`, `plasma`, `vibeos`, `de`.
  # sudo-rs here (configs/common.nix): security.sudo.* is not used. The last
  # matching rule wins: mkAfter puts this one after common.nix's
  # "ALL ALL=(ALL:ALL) SETENV: ALL", which (with targetpw) asks root's password.
  security.sudo-rs.extraRules = lib.mkAfter [
    {
      groups = [ "wheel" ];
      commands = [
        {
          command = "${c1sSwitchDe}/bin/c1s-switch-de";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];
  environment.shellAliases = {
    de = "c1s-switch-de";
    phosh = "c1s-switch-de phosh";
    gnome = "c1s-switch-de gnome";
    lomiri = "c1s-switch-de lomiri";
    plasma = "c1s-switch-de plasma-mobile";
    vibeos = "c1s-switch-de vibeos";
  };

  # Flutter's Linux engine also scans /usr/share/fonts directly. Fontconfig
  # alone works for GTK but leaves ordinary text blank in Onyx and FluffyChat.
  systemd.tmpfiles.rules = [
    "L /usr/share/fonts - - - - ${pkgs.dejavu_fonts}/share/fonts/truetype"
    # Satellite (et les autres clients gnss-share) lisent le NMEA sur
    # /run/gnss-share.sock : c'est notre socket c1s-gnss (plusieurs clients à
    # la fois, groupe c1s-gnss dont fait partie l'utilisateur).
    "L+ /run/gnss-share.sock - - - - /run/c1s-gnss/nmea.sock"
  ];

  # Apps de chaque bureau : KDE sous Plasma Mobile, GTK/Libadwaita sous Phosh
  # et VibeOS ; la liste commune ne garde que ce qui n'a pas d'équivalent natif
  # (ou n'appartient à aucun des deux). Plasma Mobile : plasma-mobile.nix.
  environment.systemPackages = [
    c1sSwitchDe # Bascule de DE (alias phosh/gnome/lomiri/plasma/vibeos/de)
    c1sDesktopSwitcher # Même bascule de DE, en appli graphique (« Changer de bureau »)
    (pkgs.callPackage ./riff-client.nix { }) # Riff : client Spotify GTK4/libadwaita adaptatif (fork de Spot, Premium requis)
    mobileAppLaunchers # FluffyChat, Element et Onyx, visibles dans Phosh
    openvelovWrapped # OpenVélo'v (client libre Vélo'v Lyon, forge.onyx.ovh)
    (mkFirefoxWebApp {
      name = "home-assistant";
      desktopName = "Home Assistant";
      comment = "Domotique (home.${base_domain_name})";
      url = "https://home.${base_domain_name}";
      icon = pkgs.fetchurl {
        url = "https://brands.home-assistant.io/homeassistant/icon.png";
        sha256 = "1h15x7b62c2155p3zwpb8njd3kphflb5yk56b9b6px6x3hrdl6dn";
      };
      categories = [ "Utility" ];
    })
  ]
  ++ (with pkgs; [
    # Cartes & navigation (Qt/SDL, sans équivalent propre à un bureau)
    gnome-maps # Cartes GNOME / OpenStreetMap (tous les bureaux, même Plasma)
    organicmaps # Cartes & navigation GPS hors-ligne
    pure-maps # Navigation GPS vectorielle & recherche POI
    osmscout-server # Backend cartes/routage hors-ligne pour Pure Maps
    mepo # Visionneuse OSM rapide pensée pour mobile
    comaps # Cartes hors ligne + itinéraires (successeur communautaire d'Organic Maps)
    satellite # Satellites GNSS visibles + enregistrement de trace GPX (lit /run/gnss-share.sock)
    # Matrix : tous les clients, pour comparer (FluffyChat/Element via mobileAppLaunchers)
    fractal # Client Matrix GTK4 natif
    kdePackages.neochat # Client Matrix Kirigami
    # Client Matrix Cinny (Tauri), sans sa barre de titre (titre, agrandir,
    # fermer) : inutile sur un téléphone où la fenêtre est plein écran.
    # Sons (notification, invitation) : chaque AudioContext démarre « running »
    # à sa création et ne se suspend plus jamais ; WebKit envoie alors du
    # silence en continu à PipeWire (~30 % d'un cœur, sortie audio ouverte :
    # sleepd ne met plus le téléphone en veille, 16 et 17-12). On le suspend
    # dès sa création, puis dès que chaque son est fini.
    (
      (cinny-desktop.override {
        cinny = cinny.override {
          cinny-unwrapped = cinny-unwrapped.overrideAttrs (old: {
            postPatch = (old.postPatch or "") + ''
              substituteInPlace src/app/hooks/useSound.ts \
                --replace-fail '    audioContextRef.current = audioContext;' \
                  '    audioContextRef.current = audioContext;
                  audioContext.suspend();' \
                --replace-fail '    source.start();' \
                  '    source.onended = () => { audioContext.suspend(); };
                  source.start();'
            '';
          });
        };
      }).overrideAttrs
        (old: {
          postPatch = (old.postPatch or "") + ''
            substituteInPlace src/lib.rs \
              --replace-fail '.title("Cinny")' '.title("Cinny").decorations(false)'
          '';
        })
    )
    # Messageries sans équivalent KDE
    flare-signal # Client Signal GTK4/Libadwaita
    telegram-desktop # Client Telegram officiel
    dissent # Client Discord natif GTK4
    dino # Client XMPP/Jabber moderne
    # Firefox avec interface adaptée aux écrans de téléphone. Les sites le
    # voient comme Firefox Android (version mobile des pages) ; l'extension
    # User-Agent Switcher repasse un site ou tout en « bureau ». La position
    # passe par geoclue (section [firefox] autorisée).
    (firefox-mobile.override {
      wrapFirefox =
        browser: args:
        let
          v = lib.versions.major firefox-unwrapped.version;
        in
        wrapFirefox browser (
          args
          // {
            extraPrefs = (args.extraPrefs or "") + ''
              pref("general.useragent.override", "Mozilla/5.0 (Android 15; Mobile; rv:${v}.0) Gecko/${v}.0 Firefox/${v}.0");
              pref("geo.provider.use_geoclue", true);
              pref("geo.enabled", true);
              // Pas de lecture automatique, même silencieuse (Web Audio) : un onglet
              // (Windy) gardait un flux PipeWire ouvert, ~25 % de cœur écran éteint.
              pref("media.autoplay.default", 5);
              pref("media.autoplay.blocking_policy", 2);
            '';
            extraPolicies = (args.extraPolicies or { }) // {
              ExtensionSettings = {
                "{a6c4a591-f1b2-4f03-b3ff-767e5bedf4e7}" = {
                  installation_mode = "normal_installed";
                  install_url = "https://addons.mozilla.org/firefox/downloads/latest/user-agent-string-switcher/latest.xpi";
                };
              };
            };
          }
        );
    })
    high-tide # Client TIDAL natif Libadwaita
    # Stylet
    rnote # Prise de notes manuscrites & croquis (stylet/tactile)
    xournalpp # Annotation PDF & prise de notes au stylet
    pdfarranger # Fusionner, découper et réorganiser des PDF
    # Sécurité & sync
    gnome-secrets # Coffre-fort KeePass (.kdbx) Libadwaita, plus fluide que KeePassXC au doigt (tous les bureaux)
    keepassxc # Gestionnaire de mots de passe KeePass complet
    nextcloud-client # Client de synchro Nextcloud (fichiers/photos)
    rclone # Sync & montage WebDAV / Nextcloud en CLI
    vdirsyncer # Sync CardDAV/CalDAV CLI (Nextcloud Contacts/Agenda)
    croc # Transfert de fichiers pair-à-pair en CLI
    shattered-pixel-dungeon # Roguelike tactique (très adapté écran tactile)
    # Matériel & boîte à outils CLI
    alsa-utils
    e2fsprogs
    libgpiod
    evtest
    i2c-tools
    libcameraC1s
    v4l-utils
    usbutils
    pciutils
    iw
    upower
    mesa-demos
    powertop # Diagnostic consommation électrique
    btop # Moniteur système terminal tactile/souris
    htop # Moniteur de processus léger
    wl-clipboard # Copier-coller Wayland CLI (wl-copy / wl-paste)
    mosh # Shell distant résilient aux coupures 4G/Wi-Fi
    tmux # Multiplexeur de terminal
    tailscale # VPN mesh WireGuard zéro-config
    ktailctl # Interface Tailscale tactile (Kirigami) : Plasma Mobile n'a ni zone de notification ni tuile Tailscale
    wireguard-tools # Outils WireGuard (wg / wg-quick)
    iperf3 # Mesure de débit réseau
    mtr # Diagnostic traceroute + ping en temps réel
    librespeed-cli # Test de débit LibreSpeed en CLI
    git # Contrôle de version
    jq # Manipulation JSON en CLI
    ripgrep # Recherche rapide (rg)
    fd # Recherche de fichiers rapide
    bat # cat avec coloration syntaxique
    micro # Éditeur terminal intuitif (raccourcis classiques)
  ])
  ++ lib.optionals (config.c1s.desktop != "plasma-mobile") (
    [
      phoshTour # Visite guidée Phosh (phosh.mobi)
      pfsOpen # Open File (explorateur de fichiers mobile Phosh)
    ]
    ++ (with pkgs; [
      # 1. Transports
      diebahn # Railway / DieBahn (horaires & itinéraires trains/TC)
      # 2. Essentiels Téléphone & PIM
      calls # Appels téléphoniques Phosh/GNOME
      chatty # SMS/MMS
      mmsd-tng # Daemon MMS
      gnome-contacts # Carnet d'adresses adaptatif
      gnome-calendar # Agenda adaptatif
      gnome-clocks # Réveils, minuteurs, chronomètre, fuseaux
      gnome-calculator # Calculatrice adaptative
      gnome-weather # Météo GNOME
      mousam # Météo Libadwaita épurée
      gnome-solanum # Minuteur Pomodoro tactile
      health # Suivi santé & activité GNOME
      # 3. Notes & Tâches
      iotas # Notes Markdown mobile-first (sync Nextcloud)
      folio # Prise de notes Markdown Libadwaita
      gnome-text-editor # Éditeur de texte léger GTK4
      errands # Gestionnaire de tâches Libadwaita
      planify # Gestionnaire de tâches & projets (Todoist/CalDAV)
      # 4. Mail
      geary # Client mail adaptatif
      # 5. Web, RSS, Podcasts & Savoir (complète Epiphany)
      tangram # Conteneur de web-apps isolées Libadwaita
      newsflash # Lecteur RSS adaptatif
      gnome-podcasts # Lecteur de podcasts adaptatif
      papers # Visionneuse PDF/documents GTK4
      wike # Lecteur Wikipédia Libadwaita
      dialect # Traducteur Libadwaita (LibreTranslate/Google/DeepL)
      wordbook # Dictionnaire hors-ligne Libadwaita
      # 6. Musique, Radio & Audio
      amberol # Lecteur audio minimaliste et adaptatif
      gapless # Lecteur musique GTK4 rapide (ex-G4Music)
      decibels # Lecteur de fichiers audio simple GNOME
      shortwave # Radio internet Libadwaita
      monophony # Streaming musique YouTube GTK4
      mousai # Identification de musique type Shazam
      gnome-sound-recorder # Dictaphone adaptatif
      blanket # Bruits blancs & sons d'ambiance
      # 7. Vidéo, YouTube & Photos
      livi # Lecteur vidéo mobile-first (μPlayer)
      showtime # Lecteur vidéo moderne GNOME
      clapper # Lecteur vidéo GTK4 accéléré OpenGL
      pipeline # Client YouTube & PeerTube Libadwaita (sans pub)
      parabolic # Téléchargeur vidéo/audio yt-dlp Libadwaita
      video-trimmer # Découpage rapide de vidéos
      loupe # Visionneuse d'images GTK4 tactile (pinch/swipe)
      snapshot # Appareil photo GTK4 (caméras c1s S5K3J1/2LD/2LA/GW2 via libcamera SoftISP)
      kooha # Enregistreur d'écran Wayland simple
      gnome-network-displays # Diffusion d'écran sans fil Miracast/Chromecast
      # 8. Sécurité, 2FA, QR Codes & Vie privée
      authenticator # Générateur 2FA TOTP/HOTP Libadwaita
      numberstation # Authentificateur TOTP pensé mobile
      gnome-decoder # Scanner & générateur de QR codes
      metadata-cleaner # Suppression des métadonnées EXIF/mat2
      gnome-obfuscate # Floutage/caviardage d'images
      collision # Vérification de sommes de contrôle (SHA/MD5)
      # 9. Fichiers & Partage (localsend & valent via programs.*)
      portfolio-filemanager # Explorateur de fichiers pensé mobile (Phosh)
      nautilus # Gestionnaire de fichiers GNOME
      file-roller # Gestionnaire d'archives
      warp # Transfert de fichiers chiffré (Magic Wormhole GTK4)
      fragments # Client BitTorrent Libadwaita
      # 10. Réglages & Système
      bazaar # Boutique d'apps Flatpak/Flathub (recommandée Phosh)
      phosh-mobile-settings # Réglages spécifiques Phosh (clavier, mises en page, capteurs)
      resources # Moniteur système Libadwaita (CPU, RAM, GPU, batterie)
      mission-center # Moniteur système détaillé GTK4
      gnome-power-manager # Statistiques d'alimentation & batterie
      gnome-disk-utility # Gestionnaire de disques & partitions
      baobab # Analyseur d'utilisation du disque
      gnome-logs # Visionneuse des journaux systemd
      pwvucontrol # Contrôle de volume PipeWire GTK4
      helvum # Matrice de routage audio PipeWire
      dconf-editor # Éditeur de clés GSettings/dconf
      wdisplays # Configuration graphique des écrans Wayland
      smile # Sélecteur d'émojis rapide
      gnome-characters # Table des caractères & symboles
      switcheroo # Convertisseur de formats d'images
      curtail # Compresseur d'images PNG/JPEG/WebP
      grim # Capture d'écran Wayland CLI
      slurp # Sélection de zone à l'écran Wayland
      wayvnc # Serveur VNC pour compositor wlroots/phoc
      # 11. Jeux tactiles
      gnome-2048 # 2048 tactile
      gnome-sudoku # Sudoku (jouable au doigt ou au S-Pen)
      gnome-mines # Démineur
      gnome-chess # Échecs
      gnome-mahjongg # Mahjong solitaire
      hitori # Puzzle logique Hitori
      quadrapassel # Tetris GNOME
      crosswords # Mots croisés GTK4
      iagno # Reversi / Othello
      swell-foop # Puzzle SameGame
      lightsoff # Puzzle Lights Off
      gnome-klotski # Casse-tête coulissant Klotski
      gnome-tetravex # Puzzle Tetravex
    ])
  );

  # Android apps via Waydroid (kernel binderfs déjà actif, image arm64
  # téléchargée par `waydroid init`). Audio via le socket Pulse de PipeWire.
  # Position en intérieur : sans satellite la puce GPS ne donne rien. GeoClue
  # se localise aussi par les bornes Wi-Fi visibles via BeaconDB (successeur
  # communautaire de Mozilla Location Service, sans compte), puis le GPS
  # (NMEA) prend le relais dès qu'il accroche. Choix du 18-12 : les BSSID
  # voisins partent chez BeaconDB à chaque demande de position.
  # Rotation auto : en courant, les secousses faisaient tourner l'écran tous
  # les quelques pas. Comme Android : lissage, rien tant que le téléphone
  # bouge (accélération loin de 1 g), et 0,7 s d'orientation stable.
  hardware.sensor.iio.package = pkgs.iio-sensor-proxy.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./iio-sensor-proxy-steady-orientation.patch ];
  });

  # Boussole (bcm4775-compass via iio-sensor-proxy) : polkit n'autorise la
  # réclamer qu'aux sessions actives ; geoclue, service système, se la voyait
  # refuser (« Sensor claim not allowed ») et ne donnait pas de cap.
  security.polkit.extraConfig = ''
    polkit.addRule(function (action, subject) {
      if (action.id == "net.hadess.SensorProxy.claim-sensor" &&
          subject.user == "geoclue")
        return polkit.Result.YES;
    });
  '';

  services.geoclue2 = {
    enableWifi = true;
    geoProviderUrl = "https://api.beacondb.net/v1/geolocate";
    submitData = false;
  };

  virtualisation.waydroid.enable = true;

  # Position pour les applis Android : Waydroid n'en transmet aucune. Tant que
  # le conteneur tourne (ni arrêté ni gelé), on suit GeoClue (Wi-Fi BeaconDB,
  # puis GPS) et on pousse chaque position dans Android comme fournisseur de
  # test (gps, network, fused), par un seul `waydroid shell` qui lit ses
  # commandes sur stdin. Waydroid fermé ou gelé : plus de client GeoClue, le
  # GPS s'éteint.
  systemd.services.c1s-waydroid-location = {
    description = "Feed GeoClue positions to Waydroid's Android";
    after = [ "waydroid-container.service" ];
    wantedBy = [ "multi-user.target" ];
    path = with pkgs; [
      config.virtualisation.waydroid.package
      coreutils
      gawk
      util-linux
      procps
      bash # setsid bash -c feed
    ];
    script = ''
      providers="gps network fused"
      state() { waydroid status 2>/dev/null | awk -F'\t' '/^Container:/ { print $2 }'; }
      booted() { [ "$(timeout 10 waydroid shell -- getprop sys.boot_completed 2>/dev/null)" = 1 ]; }
      setup() {
        {
          echo "appops set 0 MOCK_LOCATION allow"
          echo "cmd location set-location-enabled true"
          for p in $providers; do
            echo "cmd location providers add-test-provider $p"
            echo "cmd location providers set-test-provider-enabled $p true"
          done
        } | timeout 30 waydroid shell >/dev/null 2>&1
      }
      feed() {
        runuser -u ${username} -- env LC_ALL=C stdbuf -oL \
          ${config.services.geoclue2.package}/libexec/geoclue-2.0/demos/where-am-i -t 86400 -a 8 \
          | awk -v providers="$providers" '
              /^Latitude:/ { lat = $2 } /^Longitude:/ { lon = $2 }
              /^Accuracy:/ {
                gsub(/°/, "", lat); gsub(/°/, "", lon)
                n = split(providers, p, " ")
                for (i = 1; i <= n; i++)
                  printf "cmd location providers set-test-provider-location %s --location %s,%s --accuracy %s\n", p[i], lat, lon, $2
                fflush()
              }' \
          | waydroid shell >/dev/null 2>&1
      }
      while true; do
        if [ "$(state)" = RUNNING ] && booted && setup; then
          echo "Waydroid running: feeding positions"
          setsid bash -c "$(declare -f feed); providers='$providers'; feed" &
          pid=$!
          while [ "$(state)" = RUNNING ] && kill -0 "$pid" 2>/dev/null; do sleep 10; done
          kill -- -"$pid" 2>/dev/null
          wait "$pid" 2>/dev/null
          echo "Waydroid stopped or frozen: feed stopped"
        fi
        sleep 10
      done
    '';
  };

  # Plasma Mobile is the base profile; Phosh remains available as a fallback.
  specialisation = lib.mkMerge [
    {
      phosh.configuration.c1s.desktop = "phosh";

      #
      # gnome.configuration = {
      #   services.desktopManager.phosh.enable = lib.mkForce false;
      #
      #   services.desktopManager.gnome.enable = true;
      #   services.displayManager = {
      #     gdm.enable = true;
      #     autoLogin = {
      #       enable = true;
      #       user = username;
      #     };
      #   };
      # };

      # VibeOS par-dessus GNOME 51 : apps + launcher + extension + session.
      vibeos.configuration = {
        c1s.desktop = "vibeos";
        services.desktopManager.phosh.enable = lib.mkForce false;

        services.desktopManager.gnome.enable = true;
        services.displayManager = {
          gdm.enable = true;
          autoLogin = {
            enable = true;
            user = username;
          };
        };

        # mutter patché VibeOS : panneau alimenté pour l'AOD + échelle 3
        # en 1080 (les 8 patches s'appliquent propres au mutter 51.x).
        nixpkgs.overlays = [
          vibeosNix.overlays.mutter-vibeos
        ];

        # Module et paquets fournis par le flake VibeOS (nixpkgs suivi du flake principal).
        imports = [ vibeosNix.nixosModules.vibeos ];

        vibeos.enable = true;

        # vibeos-nix drops each package's gschemas.compiled and counts on NixOS
        # compiling the system schemas, which it does not: vibeos-launcher found
        # no vibeos.Shell schema and crashed in a loop (lock screen dead).
        # Compile them in system-path, as wrapGAppsHook would for an app.
        environment.extraSetup = ''
          if [ -w "$out/share/glib-2.0/schemas" ]; then
            ${pkgs.buildPackages.glib.dev}/bin/glib-compile-schemas "$out/share/glib-2.0/schemas"
          fi
        '';

        # Le pin mobile-nixos fournit désormais GNOME Shell 51.1 (exigé par
        # l'extension VibeOS : shell-version ["51"]), la session GDM « vibeos »
        # reste donc activée par défaut via vibeos.enable = true.

        # Le CallAudio reste celui du device (default.nix, c1sCallAudiod) :
        # ne PAS activer vibeos.callAudio.exynos ici — les deux services
        # veulent le nom org.mobian_project.CallAudio.

        # La veille écran-off est assurée pour tous les DE par c1s-sleepd
        # (./sleep.nix : sleepd VibeOS + décrochage brcmfmac) : pas de
        # second démon r8s-sleepd ici.
        vibeos.sleepd.enable = false;
      };
    }
    # Bureaux à l'essai (c1s.experimentalDesktops), longs à compiler
    (lib.mkIf config.c1s.experimentalDesktops {
      # GNOME Shell mobile (branches mobiles de mutter/gnome-shell, chuangzhu/nixpkgs-gnome-mobile)
      gnome-mobile.configuration = {
        imports = [ "${inputs.gnome-mobile}/module.nix" ];
        c1s.desktop = "gnome-mobile";
        services.desktopManager.phosh.enable = lib.mkForce false;
        services.displayManager.autoLogin = {
          enable = true;
          user = username;
        };
      };

      # Sxmo (Simple X Mobile, version sway) : shells/sxmo
      sxmo.configuration.c1s.desktop = "sxmo";

      # Cutie Shell (Droidian) : shells/cutie
      cutie.configuration.c1s.desktop = "cutie";

      # Lomiri (Ubuntu Touch), pas dans le cache aarch64 : compilé sur jonquille
      lomiri.configuration = {
        c1s.desktop = "lomiri";
        services.desktopManager.phosh.enable = lib.mkForce false;

        services.xserver.enable = true;
        services.desktopManager.lomiri.enable = true;
        services.xserver.displayManager.lightdm.enable = true;
        services.displayManager = {
          autoLogin = {
            enable = true;
            user = username;
          };
          defaultSession = "lomiri";
        };

        xdg.portal = {
          enable = true;
          extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
          config.common.default = "*";
        };
      };
    })
  ];

  system.stateVersion = lib.mkForce "26.11";
}
