{
  config,
  lib,
  pkgs,
  username,
  ...
}:

let
  # Suggestions de mots (Hunspell de Qt Virtual Keyboard) : plasma-keyboard les
  # coupe en dur (ImhNoPredictiveText), car Hunspell suit mal le curseur quand
  # l'appli le déplace (sélection à la souris). Sur le téléphone on tape surtout
  # au doigt : on les rend, sauf aux champs qui demandent déjà de s'en passer.
  plasmaKeyboard = pkgs.kdePackages.plasma-keyboard.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace src/inputlisteneritem.cpp \
        --replace-fail 'qtHints |= Qt::ImhNoPredictiveText;' ""
    '';
  });
  # Qt VK cherche « <locale>.dic » (fr_FR, en_US…) là où le wrapper nixpkgs de
  # plasma-keyboard le pointe : /run/current-system/sw/share/hunspell.
  hunspellData = pkgs.runCommand "c1s-hunspell-qtvk" { } ''
    d=$out/share/hunspell
    mkdir -p $d
    for l in fr_FR fr_CA; do
      ln -s ${pkgs.hunspellDicts.fr-any}/share/hunspell/fr-toutesvariantes.aff $d/$l.aff
      ln -s ${pkgs.hunspellDicts.fr-any}/share/hunspell/fr-toutesvariantes.dic $d/$l.dic
    done
    ln -s ${pkgs.hunspellDicts.en_US}/share/hunspell/en_US.{aff,dic} $d/
    ln -s ${pkgs.hunspellDicts.en_GB-ise}/share/hunspell/en_GB.{aff,dic} $d/
  '';


  # hatch01/nixpkgs@c52f1c4b9ac1, until the pinned nixpkgs-patched includes it.
  plasmaMobile = pkgs.kdePackages.plasma-mobile.overrideAttrs (old: {
    # Match running windows to launchers through their desktop file (case,
    # StartupWMClass, X-Flatpak-RenamedFrom), not only "<app_id>.desktop":
    # otherwise tapping the icon of an app whose app_id differs from its
    # desktop file name starts a second instance (13-12: two FluffyChat
    # instances fighting over their SQLite database, ~7 W for 1 h 45).
    # The quick settings row shown with the drawer half open had empty, dead
    # tiles: see the patch.
    patches = (old.patches or [ ]) ++ [
      ./plasma-mobile-match-running-apps.patch
      ./plasma-mobile-quicksettings-minimized.patch
    ];
    # "Clear All Notifications" only dropped expired notifications. On the
    # phone almost none expire (no popup timeout once in the drawer), so the
    # button did nothing: also close the others, groups included.
    postPatch = (old.postPatch or "") + ''
      substituteInPlace components/mobileshell/qml/widgets/notifications/NotificationsWidget.qml \
        --replace-fail \
          'historyModel.clear(NotificationManager.Notifications.ClearExpired);' \
          'historyModel.clear(NotificationManager.Notifications.ClearExpired);
        for (let i = historyModel.count - 1; i >= 0; --i) {
            historyModel.close(historyModel.index(i, 0));
        }'
      substituteInPlace envmanager/config.h \
        --replace-fail /usr/share/applications/org.kde.plasma.keyboard.desktop \
          ${plasmaKeyboard}/share/applications/org.kde.plasma.keyboard.desktop
    '';
  });
in
{
  options.c1s.experimentalDesktops = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Include the desktops being tried out (GNOME Shell mobile, Sxmo, Cutie, Lomiri) as specialisations.";
  };

  options.c1s.desktop = lib.mkOption {
    type = lib.types.enum [
      "phosh"
      "plasma-mobile"
      "vibeos"
      "lomiri"
      "gnome-mobile"
      "sxmo"
      "cutie"
      "glacier"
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

    # Baloo indexes every file the user owns: a desktop search nobody uses on
    # the phone, run for nothing on the battery.
    environment.etc."xdg/baloofilerc".text = ''
      [Basic Settings]
      Indexing-Enabled=false
    '';

    # Screen off after 60 s, 10 s once locked: c1s-sleepd suspends the phone
    # only when the panel is off. The locked timeout only counts when
    # TurnOffDisplayWhenIdle is on; with it off (as found 16-12) a locked
    # phone kept its screen lit and never slept.
    environment.etc."xdg/powerdevilrc".text = ''
      [AC][Display]
      TurnOffDisplayWhenIdle=true
      TurnOffDisplayIdleTimeoutSec=60
      TurnOffDisplayIdleTimeoutWhenLockedSec=10

      [Battery][Display]
      TurnOffDisplayWhenIdle=true
      TurnOffDisplayIdleTimeoutSec=60
      TurnOffDisplayIdleTimeoutWhenLockedSec=10

      [LowBattery][Display]
      TurnOffDisplayWhenIdle=true
      TurnOffDisplayIdleTimeoutSec=60
      TurnOffDisplayIdleTimeoutWhenLockedSec=10
    '';


    # Spacebar takes SMS and MMS through the telephony daemon of plasma-dialer:
    # mmsd-tng, there for Chatty, would consume the MMS notifications first.
    systemd.user.services.mmsd.wantedBy = lib.mkForce [ ];

    # Apps KDE (Kirigami, pensées mobile) : la liste GTK de default.nix ne sert
    # qu'à Phosh et VibeOS.
    environment.systemPackages = with pkgs.kdePackages; [
      bluez-qt # QML org.kde.bluezqt, requis par BluetoothInfo du shell mobile
      plasmaMobile
      plasma-nano
      plasmaKeyboard
      hunspellData # dictionnaires des suggestions
      # Réglages mobiles (une colonne, pensés pour le vertical) : les Réglages
      # bureau (systemsettings) gardent un volet latéral qui ne se replie pas.
      plasma-settings
      # Téléphone & PIM
      plasma-dialer # Appels
      spacebar # SMS/MMS
      plasma-phonebook # Contacts
      merkuro # Agenda, tâches, contacts (Akonadi)
      kclock # Réveils, minuteurs, chronomètre
      kweather # Météo
      kalk # Calculatrice
      francis # Minuteur Pomodoro
      # Transports
      itinerary # Billets, réservations et trajets
      ktrip # Horaires des transports en commun
      # Web, notes & lecture
      qmlkonsole # Terminal
      marknote # Notes Markdown
      alligator # Lecteur RSS
      kasts # Podcasts (sync Nextcloud / gPodder)
      okular # Visionneuse PDF/documents
      # Musique, vidéo & photos
      elisa # Lecteur de musique
      audiotube # YouTube Music
      plasmatube # YouTube / PeerTube
      dragon # Lecteur vidéo simple
      krecorder # Dictaphone
      koko # Galerie photo
      spectacle # Captures et enregistrements d'écran
      # Appareil photo : GNOME Camera (Snapshot) plutôt que Plasma Camera, même
      # sous Plasma (plus fluide sur le c1s, via PipeWire et libcamera SoftISP)
      pkgs.snapshot
      # Sécurité & QR
      keysmith # Codes 2FA TOTP/HOTP
      qrca # Scanner de QR codes
      # Fichiers & système
      dolphin # Gestionnaire de fichiers
      ark # Archives
      filelight # Utilisation du disque
      plasma-systemmonitor # Moniteur système
      # Jeux
      kmahjongg # Mahjong solitaire
      ksudoku # Sudoku
      kmines # Démineur
      kpat # Solitaires
    ];
  };
}
