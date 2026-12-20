{
  lib,
  stdenv,
  fetchFromGitHub,
  pkgs,
}:
# Glacier (Nemo Mobile's shell, on Lipstick) and the Sailfish OS middleware
# it builds on. Versions, sources and patches follow nemomobile-ux's Arch
# packaging (nemo-packaging); sources.nix is generated from its PKGBUILDs.
#
# Phase 1: the libraries Lipstick and Glacier link to. The daemons they talk
# to at run time (mce, dsme, timed, ngfd, usb-moded, ofono, profiled...) come
# in a second phase, with the NixOS module.
let
  sources = import ./sources.nix;
  qt6 = pkgs.qt6;
  kde = pkgs.kdePackages;

  src =
    name:
    fetchFromGitHub {
      inherit (sources.${name})
        owner
        repo
        rev
        hash
        ;
    };
  version = name: lib.removePrefix "mer/" sources.${name}.version;

  # dbus-gmain, which several Sailfish C daemons carry as a git submodule
  dbusGmain = fetchFromGitHub {
    owner = "sailfishos-mirror";
    repo = "dbus-glib";
    rev = "d42176ae4763e5288ef37ea314fe58387faf2005";
    hash = "sha256-1puASaoWx56lOGv2ScYg94wkiKwFeff0lljOcVX7icg=";
  };

  # Debian-style /usr and /etc paths in qmake files -> the package's prefix.
  # Install paths taken from Qt's own ($$[QT_INSTALL_LIBS]...) point into the
  # read-only qtbase: move them to $out too, mkspecs features in $out/mkspecs
  # (where qtbase's setup hook puts them on QMAKEPATH for the packages after).
  qmakeFixPaths = ''
    find . \( -name '*.pro' -o -name '*.pri' -o -name '*.prf' \) -exec sed -E -i \
      -e 's#\$\$\[QT_(INSTALL|HOST)_BINS\]/(lrelease|lupdate)#\2#g' \
      -e 's#\$\$targetPath\((lrelease|lupdate)\)#\1#g' \
      -e 's#\$\$\[QT_(INSTALL|HOST)_(ARCH)?DATA\]/mkspecs#$$NIX_OUTPUT_OUT/mkspecs#g' \
      -e 's#\$\$\[QMAKE_MKSPECS\]#$$NIX_OUTPUT_OUT/mkspecs#g' \
      -e 's#\$\$\[QT_INSTALL_PREFIX\]/share/qt[^/]*/mkspecs#$$NIX_OUTPUT_OUT/mkspecs#g' \
      -e 's#\$\$\[QT_INSTALL_QML\]#$$NIX_OUTPUT_QML#g' \
      -e 's#\$\$\[QT_INSTALL_PLUGINS\]#$$NIX_OUTPUT_PLUGIN#g' \
      -e 's#\$\$\[QT_INSTALL_PREFIX\]#$$NIX_OUTPUT_OUT#g' \
      -e 's#\$\$\[QT_INSTALL_LIBS\]#$$NIX_OUTPUT_OUT/lib#g' \
      -e 's#\$\$\[QT_INSTALL_HEADERS\]#$$NIX_OUTPUT_OUT/include#g' \
      -e 's#\$\$\[QT_INSTALL_EXAMPLES\]#$$NIX_OUTPUT_OUT/examples#g' \
      -e 's#(target\.path *\+?= *)\$\$\[QT_INSTALL_BINS\]#\1$$NIX_OUTPUT_OUT/bin#g' \
      -e 's#\$\$\((DESTDIR|DEBIAN_DESTDIR)\)/usr/#$$NIX_OUTPUT_OUT/#g' \
      -e 's#\$\$\(DESTDIR\)/etc/#$$NIX_OUTPUT_OUT/etc/#g' \
      -e 's#([= ])/usr/#\1$$NIX_OUTPUT_OUT/#g' \
      -e 's#([= ])/etc/#\1$$NIX_OUTPUT_OUT/etc/#g' \
      -e 's#([= ])/opt/#\1$$NIX_OUTPUT_OUT/opt/#g' \
      -e 's#PREFIX *= */usr(/local)?$#PREFIX = $$NIX_OUTPUT_OUT#' \
      -e 's#^prefix=/usr$#prefix='"$out"'#' {} +
  '';

  common = name: {
    pname = name;
    version = version name;
    src = src name;
    patches = lib.optionals (builtins.pathExists ./patches/${name}) (
      map (p: ./patches/${name}/${p}) (
        lib.filter (lib.hasSuffix ".patch") (builtins.attrNames (builtins.readDir ./patches/${name}))
      )
    );
    meta = {
      homepage = "https://github.com/${sources.${name}.owner}/${sources.${name}.repo}";
      platforms = lib.platforms.linux;
    };
  };

  # Qt6 library or plugin built with qmake6
  qmakePkg =
    name:
    {
      deps ? [ ],
      extraPostPatch ? "",
      qmakeFlags ? [ ],
      ...
    }@args:
    stdenv.mkDerivation (
      common name
      // {
        nativeBuildInputs = [
          qt6.qmake
          qt6.qttools
          qt6.wrapQtAppsHook
          pkgs.pkg-config
        ];
        buildInputs = [
          qt6.qtbase
          qt6.qtdeclarative
        ];
        propagatedBuildInputs = deps;
        qmakeFlags = [
          "VERSION=${version name}"
          # qmake's lrelease feature looks in qtbase, lrelease is in qttools
          "QMAKE_LRELEASE=${qt6.qttools}/bin/lrelease"
        ]
        ++ qmakeFlags;
        postPatch = qmakeFixPaths + extraPostPatch;
        dontWrapQtApps = true;
      }
      // removeAttrs args [
        "deps"
        "extraPostPatch"
        "qmakeFlags"
      ]
    );

  cmakePkg =
    name:
    {
      deps ? [ ],
      ...
    }@args:
    stdenv.mkDerivation (
      common name
      // {
        nativeBuildInputs = [
          pkgs.cmake
          pkgs.pkg-config
          qt6.qttools
          qt6.wrapQtAppsHook
          kde.extra-cmake-modules
        ];
        buildInputs = [
          qt6.qtbase
          qt6.qtdeclarative
        ];
        propagatedBuildInputs = deps;
      }
      // removeAttrs args [ "deps" ]
    );

  # Plain C library or daemon (Makefile, autotools or meson)
  cPkg =
    name:
    {
      deps ? [ ],
      ...
    }@args:
    stdenv.mkDerivation (
      common name
      // {
        nativeBuildInputs = [ pkgs.pkg-config ];
        propagatedBuildInputs = deps;
        # Their Makefiles install to DESTDIR + /usr: flatten that, and point
        # the pkg-config files (prefix=/usr) at $out
        makeFlags = [ "DESTDIR=$(out)" ];
        postInstall = ''
          if [ -d $out/usr ]; then cp -r $out/usr/. $out/ && rm -rf $out/usr; fi
          find $out -name '*.pc' -exec sed -i -e "s|=/usr|=$out|" -e "s|^libdir=/lib|libdir=$out/lib|" {} +
        ''
        + (args.postInstall or "");
      }
      // removeAttrs args [
        "deps"
        "postInstall"
      ]
    );
in
lib.makeScope pkgs.newScope (
  self: with self; {
    inherit dbusGmain;

    # --- C libraries ---------------------------------------------------
    libdsme = cPkg "libdsme" {
      deps = [ pkgs.glib ];
      buildInputs = [ pkgs.check ];
      installTargets = [
        "install_main"
        "install_devel"
      ];
    };
    mce-headers = cPkg "mce-headers" { dontBuild = true; };
    libglibutil = cPkg "libglibutil" {
      deps = [ pkgs.glib ];
      buildFlags = [
        "KEEP_SYMBOLS=1"
        "release"
        "pkgconfig"
      ];
      installTargets = [ "install-dev" ];
    };
    libiphb = cPkg "libiphb" {
      deps = [
        pkgs.dbus-glib
        libdsme
      ];
      nativeBuildInputs = [
        pkgs.pkg-config
        pkgs.autoreconfHook
      ];
      buildInputs = [ mce-headers ];
      preAutoreconf = ''
        cp -r ${dbusGmain}/. dbus-gmain/ && chmod -R u+w dbus-gmain
        sed -i 's/^SUBDIRS = dbus-gmain src tests/SUBDIRS = dbus-gmain src/' Makefile.am
      '';
      makeFlags = [ ];
      configureFlags = [ "--disable-static" ];
    };
    libresource = cPkg "libresource" {
      deps = [ pkgs.dbus-glib ];
      nativeBuildInputs = [
        pkgs.pkg-config
        pkgs.autoreconfHook
      ];
      buildInputs = [ pkgs.check ];
      preAutoreconf = ''
        cp -r ${dbusGmain}/. dbus-gmain/ && chmod -R u+w dbus-gmain
        echo ${version "libresource"} > .tarball-version
      '';
      makeFlags = [ ];
      enableParallelBuilding = false;
      configureFlags = [ "--disable-static" ];
    };
    libngf = cPkg "libngf" {
      deps = [ pkgs.dbus-glib ];
      nativeBuildInputs = [
        pkgs.pkg-config
        pkgs.autoreconfHook
      ];
      buildInputs = [ pkgs.check ];
      makeFlags = [ ];
      configureFlags = [ "--disable-static" ];
    };
    sailfish-access-control = cPkg "sailfish-access-control" {
      deps = [ pkgs.glib ];
      # Arch builds it from its glib/ directory
      sourceRoot = "source/glib";
      patchFlags = [ "-p2" ];
      makeFlags = [
        "ROOT=$(out)"
        "VERSION=${version "sailfish-access-control"}"
      ];
      buildFlags = [
        "all"
        "sailfishaccesscontrol.pc"
      ];
      installTargets = [
        "install-libsailfishaccesscontrol"
        "install-libsailfishaccesscontrol-dev"
      ];
    };

    # --- Qt6 libraries -------------------------------------------------
    qtfeedback = qmakePkg "qtfeedback" {
      nativeBuildInputs = [
        qt6.qmake
        qt6.qttools
        pkgs.perl
        pkgs.pkg-config
      ];
      qmakeFlags = [
        "CONFIG+=package"
        "multimedia_disabled=yes"
      ];
    };
    amber-mpris = qmakePkg "amber-mpris" { };
    mlite = qmakePkg "mlite" {
      deps = [ pkgs.dconf ];
      extraPostPatch = ''
        sed -i -e 's|/usr/libexec|$$NIX_OUTPUT_OUT/libexec|' tools/mliteremoteaction/mliteremoteaction.pro
      '';
    };
    nemo-keepalive = qmakePkg "nemo-keepalive" {
      deps = [
        libiphb
        mce-headers
      ];
    };
    libresourceqt = qmakePkg "libresourceqt" { deps = [ libresource ]; };
    libmce-qt = qmakePkg "libmce-qt" { buildInputs = [ mce-headers ]; };
    nemo-qml-plugin-dbus = qmakePkg "nemo-qml-plugin-dbus" { qmakeFlags = [ "src" ]; };
    nemo-qml-plugin-devicelock = qmakePkg "nemo-qml-plugin-devicelock" {
      deps = [
        nemo-qml-plugin-dbus
        nemo-keepalive
        pkgs.systemdLibs
      ];
      extraPostPatch = ''
        sed -i "s|libsystemd-daemon|libsystemd|g" src/nemo-devicelock/host/host.pro src/daemon/daemon.pro
      '';
    };
    libiodata = qmakePkg "libiodata" {
      nativeBuildInputs = [
        qt6.qmake
        pkgs.bison
        pkgs.flex
        pkgs.pkg-config
      ];
      extraPostPatch = ''
        sed -i "s@define LOG_LEVEL LOG_WARNING@define LOG_LEVEL LOG_NONE@" src/log.h
      '';
      buildInputs = [
        qt6.qtbase
        pkgs.libxcrypt
      ];
      enableParallelBuilding = false;
      preConfigure = "export IODATA_VERSION=${version "libiodata"}";
    };
    libprofile-qt = qmakePkg "libprofile-qt" { buildInputs = [ sailfish-access-control ]; };
    libmlocale = qmakePkg "libmlocale" { deps = [ pkgs.icu ]; };
    nemo-qml-plugin-models = qmakePkg "nemo-qml-plugin-models" {
      deps = [
        nemo-qml-plugin-dbus
        libmlocale
      ];
    };
    libconnman-qt = qmakePkg "libconnman-qt" { qmakeFlags = [ "-r" ]; };
    libqofono = qmakePkg "libqofono" { };
    libqofonoext = qmakePkg "libqofonoext" { deps = [ libqofono ]; };
    nemo-qml-plugin-connectivity = qmakePkg "nemo-qml-plugin-connectivity" {
      deps = [
        libconnman-qt
        libqofonoext
        libqofono
      ];
    };
    libngf-qt = qmakePkg "libngf-qt" {
      deps = [
        libngf
        qtfeedback
      ];
    };
    nemo-qml-plugin-configuration = qmakePkg "nemo-qml-plugin-configuration" {
      deps = [
        mlite
        nemo-qml-plugin-dbus
      ];
    };
    nemo-qml-plugin-statusnotifier = qmakePkg "nemo-qml-plugin-statusnotifier" { };
    nemo-qml-plugin-notifications = qmakePkg "nemo-qml-plugin-notifications" { };
    qt-mobility-haptics-ffmemless = qmakePkg "qt-mobility-haptics-ffmemless" {
      deps = [
        qtfeedback
        libprofile-qt
      ];
      extraPostPatch = ''
        sed -i 's|-I\$\$NIX_OUTPUT_OUT/include/profile-qt|-I${libprofile-qt}/include/profile-qt|' ffmemless.pro
      '';
    };

    # usb-moded: only its headers and pkg-config file in phase 1
    usb-moded-dev = stdenv.mkDerivation {
      pname = "usb-moded-dev";
      version = version "usb-moded";
      src = src "usb-moded";
      dontBuild = true;
      installPhase = ''
        install -Dm644 -t $out/include/usb-moded src/usb_moded-dbus.h src/usb_moded-modes.h \
          src/usb_moded-appsync-dbus.h src/com.meego.usb_moded.xml
        substitute usb_moded.pc.in $out/lib/pkgconfig/usb_moded.pc \
          --replace-quiet @prefix@ $out --replace-quiet @VERSION@ ${version "usb-moded"} \
          --replace-quiet @includedir@ $out/include --replace-quiet @exec_prefix@ $out \
          --replace-quiet @libdir@ $out/lib
      '';
    };
    libusb-moded-qt = qmakePkg "libusb-moded-qt" { deps = [ usb-moded-dev ]; };

    timed = qmakePkg "timed" {
      deps = [
        sailfish-access-control
        libiodata
        libdsme
        libqofono
        pkgs.systemdLibs
      ];
      qmakeFlags = [
        "-recursive"
        "CONFIG+=dsme_dbus_if"
        "CONFIG+=ofono"
      ];
      preConfigure = ''
        export TIMED_VERSION=${version "timed"}
        mkdir -p src/h/timed-qt6
        cp src/lib/qmacro.h src/h/timed-qt6/qmacro.h
      '';
      extraPostPatch = ''
        sed -i "s|libsystemd-daemon|libsystemd|g" src/server/server.pro
      '';
    };
    nemo-qml-plugin-time = qmakePkg "nemo-qml-plugin-time" {
      deps = [
        timed
        nemo-qml-plugin-dbus
        mce-headers
      ];
    };
    nemo-qml-plugin-systemsettings = qmakePkg "nemo-qml-plugin-systemsettings" {
      deps = [
        pkgs.openssl
        libusb-moded-qt
        timed
        nemo-qml-plugin-models
        libconnman-qt
        nemo-qml-plugin-connectivity
        mlite
        nemo-qml-plugin-dbus
        libqofono
        mce-headers
        libmce-qt
        sailfish-access-control
      ];
    };

    libglacierapp = cmakePkg "libglacierapp" {
      deps = [ mlite ];
      cmakeFlags = [ "-DUSE_QT6=ON" ];
    };
    nemo-qml-plugin-settings = cmakePkg "nemo-qml-plugin-settings" { };
    nemo-theme-glacier = stdenv.mkDerivation (
      common "nemo-theme-glacier"
      // {
        dontBuild = true;
        installPhase = ''
          mkdir -p $out/share
          cp -r usr/share/* $out/share/ 2>/dev/null || cp -r . $out/share/themes-glacier
        '';
      }
    );
    qtquickcontrols-nemo = cmakePkg "qtquickcontrols-nemo" {
      deps = [
        mlite
        libglacierapp
        qt6.qtsvg
        qt6.qtshadertools
      ];
      cmakeFlags = [
        "-DBUILD_EXAMPLES=OFF"
        "-DBUILD_CONTROLS=ON"
      ];
    };

    lipstick = cmakePkg "lipstick" {
      deps = [
        qt6.qtwayland
        qt6.qtsensors
        nemo-keepalive
        libresourceqt
        mce-headers
        libmce-qt
        libngf-qt
        nemo-qml-plugin-devicelock
        nemo-qml-plugin-systemsettings
        nemo-qml-plugin-connectivity
        libdsme
        usb-moded-dev
        libusb-moded-qt
        mlite
        timed
        kde.bluez-qt
        pkgs.libpulseaudio
        pkgs.systemdLibs
        pkgs.wayland
      ];
      nativeBuildInputs = [
        pkgs.cmake
        pkgs.pkg-config
        qt6.qttools
        qt6.wrapQtAppsHook
        pkgs.wayland-scanner
      ];
    };

    glacier-settings = cmakePkg "glacier-settings" {
      deps = [
        libglacierapp
        qt6.qtpositioning
        nemo-qml-plugin-devicelock
        nemo-qml-plugin-settings
        libconnman-qt
        libmce-qt
        kde.bluez-qt
        nemo-qml-plugin-connectivity
        nemo-qml-plugin-configuration
        nemo-qml-plugin-models
        nemo-qml-plugin-systemsettings
        timed
      ];
    };
    glacier-settings-developermode = cmakePkg "glacier-settings-developermode" {
      deps = [ glacier-settings ];
    };

    glacier-home = cmakePkg "glacier-home" {
      deps = [
        lipstick
        qt6.qtmultimedia
        qt6.qtwayland
        qtfeedback
        amber-mpris
        qtquickcontrols-nemo
        libglacierapp
        nemo-qml-plugin-configuration
        nemo-qml-plugin-statusnotifier
        nemo-qml-plugin-time
        nemo-qml-plugin-notifications
        nemo-qml-plugin-connectivity
        nemo-qml-plugin-devicelock
        glacier-settings
        mlite
        libconnman-qt
        qt-mobility-haptics-ffmemless
        kde.bluez-qt
        kde.polkit-qt-1
        timed
        mce-headers
      ];
      cmakeFlags = [ "-DUSE_GEOCLUE2=OFF" ];
    };
  }
)
