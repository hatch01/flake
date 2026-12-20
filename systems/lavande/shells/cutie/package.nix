{
  lib,
  stdenv,
  fetchFromGitHub,
  cmake,
  pkg-config,
  qt6,
  kdePackages,
  wayland-protocols,
  libpulseaudio,
  systemdLibs,
  feedbackd,
  symlinkJoin,
}:
# Cutie Shell (Droidian's Qt6 shell), built from the cutie-shell GitHub
# organisation. Every component is a small CMake project; the fixes they all
# need are in mkCutie's postPatch (Debian /usr paths, Qt's QML dir in nixpkgs,
# pkg-config files that join prefix and an absolute libdir).
let
  srcs = {
    libcutiestore = {
      rev = "9eb6fbf8956e84c90194b5a2ec9dfee5d501bc0b";
      hash = "sha256-n3fL/rVmPBE4ZdbDDouMyf/2FsMMQ6SwF4agSfHYjvE=";
    };
    libatmosphere = {
      rev = "7527179290d229fb9daf3e4e801cd6796e67985f";
      hash = "sha256-P2DkPSHevuVwQHuJ9JHXyZ8pcjQ99kwgd/xdSf/ycMc=";
    };
    qml-module-cutie = {
      rev = "63bfd39aa4a295cd4c91bb12236f41ee47a54d86";
      hash = "sha256-sGT7Wldu/tVM/ec05bnzz8muH9Tn65ALJ69NbTyP2/k=";
    };
    libcutiedesktopfileparser = {
      rev = "1dfe572d5cd29331e7fef8f32042a7e5a2576d2f";
      hash = "sha256-RBQt1UKPJKmxKItrywiCAyVTHv5Y9UAdwb8pajXVQ04=";
    };
    qt6-foreign-toplevel-management = {
      rev = "2b51ab4cd19dfa41ada7e3072f06fd2653a31b3f";
      hash = "sha256-KZtconcCOd/5CXn9aHuw4NV9NwFHCmpN9swqG+8uiDI=";
    };
    qt6-output-power-management = {
      rev = "e616d30cdbb37879a16d8ccc3c7ac4a2dfa1e4d5";
      hash = "sha256-97IiT1YhkgByuoqsO1rtZOU9SWPfosFj5yN/AMCeBtg=";
    };
    qt6-screencopy = {
      rev = "ca5451deeb3504827c88499b80b05a5d78d5ca36";
      hash = "sha256-BhINGqrurs9UnJKuenrWCGlTY4f7EZLCyRFkvznX9Gk=";
    };
    libcutiewlc = {
      rev = "5475bd2fdb569a7bc409d83c893fbcd5ab0b0a78";
      hash = "sha256-JEUT9YiZW1ABtEjv3E4Q5Ebl5JQ/zJF62OVlRI6vKRA=";
    };
    qml-module-cutiewlc = {
      rev = "5380ea273fba55592c6c17bbaf5138760a6dedb3";
      hash = "sha256-PzbN44xjMXXPy7JRkJ557Z6MjZ1WARtUL5zUIBMtObg=";
    };
    libcutiefeedback = {
      rev = "7ef963be883c4a15b9b66416b034f56dbfadc0b0";
      hash = "sha256-uHM9DGZYlL9/UcrCWl7QmC+ftcQ6a9aGhXteEGDEzaY=";
    };
    libcutiemodem = {
      rev = "b55045c89f282fb724f0f41c3a14862600ecafa0";
      hash = "sha256-Sx/D5HaBWs+p6lpCQMpiD3/yDEeAFIJQoUTTDNe9B3E=";
    };
    libcutienetworking = {
      rev = "d29c06c0d49e1d9ae503635887a14c598a2de09c";
      hash = "sha256-eVIK0cuPAQ4fKnjfeKFkRbDzDS3PCkWvdWjk/9LqXvY=";
    };
    libcutievolume = {
      rev = "c9e9ef8b992b4ed464a5841ff6a21bea5e5f6b73";
      hash = "sha256-qLtqhjqcKaC0iIXrSbGGhQ2PokesVErzOWUFjdpm6HY=";
    };
    libcutienotification = {
      rev = "9e89fa34ff83c79b7255f21459bc735fcec1927b";
      hash = "sha256-ysN6HRHJbk+x6SJNK7gPxGO7yoTqWtwWLUja4RQUpa4=";
    };
    cutie-wlc = {
      rev = "c19a23c5613f3d242dcdc6c4d4deb5503d6e06e6";
      hash = "sha256-J/4lvFvl2pHID/6lJPpOO+fLsO1a7Fc/tvHeL7o6fHY=";
    };
    cutie-home = {
      rev = "396510eb5c1987d545bc9ea8d14490893713872a";
      hash = "sha256-fyEUrfwBh67t4IflbHl8JpekLhW/AhSd09k4St0NwxE=";
    };
    cutie-panel = {
      rev = "617cfa5dff7dbfa171df6d67f89747151d65cc40";
      hash = "sha256-RQ5taAEhaj5CFYvk7EenhlaUvlmRXU5OO3OkZ2Wyhdg=";
    };
    cutie-launcher = {
      rev = "19095c3691b0e1864f02bfc4c6bd2a715b7697e4";
      hash = "sha256-i4lk38H5VD0atfNTPLABVTna7r15+TIWvKybqkBGxg8=";
    };
    cutie-keyboard = {
      rev = "6f18d869397a5d7a28835ba674d13ce1f7254d10";
      hash = "sha256-qtM3PpevS2KB3YhHbi6y6DkqR4CxizOmTNiEblA4H48=";
    };
    cutie-settings = {
      rev = "35addbd65b349da65d590cdf97aefff1ee0814b1";
      hash = "sha256-O2JGtEwcN1X7TcccLlCld3b3obAmAL2qal5nTncJiqw=";
    };
    atmospheres = {
      rev = "911c2f1c137fccdccc3c9fa8cf902f97331926df";
      hash = "sha256-9g1P2rO4gHHn02sBgs49mA+abVo3Qbej2+Gh2ucOBUM=";
    };
    cutie-icon-theme = {
      rev = "61ba9b17f903264f4c5e6fabfec23632cb47d828";
      hash = "sha256-T5hIYCjquqp7VmS14CKiq/zNSsi44fiUtHlGYdaPp3c=";
    };
    cutie-sound-theme = {
      rev = "10721b40d0c0e8a504832594f26b57e6a5b2816d";
      hash = "sha256-kehs3hHRDs1nWtfXadnheUSo2LmushTVI3pSnh10E0A=";
    };
  };

  src =
    name:
    fetchFromGitHub {
      owner = "cutie-shell";
      repo = name;
      inherit (srcs.${name}) rev hash;
    };

  mkCutie =
    name:
    {
      deps ? [ ],
      qtDeps ? [ ],
      extraPostPatch ? "",
      ...
    }@args:
    stdenv.mkDerivation (
      {
        pname = name;
        version = "0-unstable-${builtins.substring 0 7 srcs.${name}.rev}";
        src = src name;

        nativeBuildInputs = [
          cmake
          pkg-config
          qt6.wrapQtAppsHook
          qt6.qttools
        ];
        buildInputs = [
          qt6.qtbase
          qt6.qtdeclarative
          qt6.qtwayland
        ]
        ++ qtDeps;
        propagatedBuildInputs = deps;

        postPatch = ''
          # Qt >= 6.10: private modules must be found explicitly; and Qt no
          # longer loads PkgConfig for the projects that use pkg_check_modules
          for f in $(find . -name CMakeLists.txt); do
            if grep -q pkg_check_modules $f && ! grep -qi 'find_package(PkgConfig' $f; then
              sed -i '/^project *(.*)/I a find_package(PkgConfig REQUIRED)' $f
            fi
            for m in $(grep -ohE 'Qt6?::[A-Za-z]+Private' $f | sed -E 's/Qt6?:://' | sort -u); do
              sed -i "0,/find_package(Qt6/s//find_package(Qt6 REQUIRED COMPONENTS $m)\nfind_package(Qt6/" $f
            done
          done
          find . -name CMakeLists.txt -exec sed -i \
            -e 's|DESTINATION /usr/bin|DESTINATION ''${CMAKE_INSTALL_BINDIR}|' \
            -e 's|qt6/qml|${qt6.qtbase.qtQmlPrefix}|g' \
            -e 's|qt''${QT_VERSION_MAJOR}/qml|${qt6.qtbase.qtQmlPrefix}|g' {} +
          find . -name '*.pc.in' -exec sed -i \
            -e 's|''${exec_prefix}/@CMAKE_INSTALL_LIBDIR@|@CMAKE_INSTALL_FULL_LIBDIR@|' \
            -e 's|''${prefix}/@CMAKE_INSTALL_INCLUDEDIR@|@CMAKE_INSTALL_FULL_INCLUDEDIR@|' {} +
        ''
        + extraPostPatch;

        meta = {
          description = "Cutie Shell component ${name}";
          homepage = "https://github.com/cutie-shell/${name}";
          platforms = lib.platforms.linux;
        };
      }
      // removeAttrs args [
        "deps"
        "qtDeps"
        "extraPostPatch"
      ]
    );

  dataPkg =
    name: from: to:
    stdenv.mkDerivation {
      pname = name;
      version = "0-unstable-${builtins.substring 0 7 srcs.${name}.rev}";
      src = src name;
      dontBuild = true;
      installPhase = ''
        mkdir -p $out/share/${to}
        cp -r ${from}/* $out/share/${to}/
      '';
    };
in
lib.makeScope qt6.newScope (
  self: with self; {
    atmospheres = dataPkg "atmospheres" "atmospheres" "atmospheres";
    cutie-icon-theme = dataPkg "cutie-icon-theme" "icons" "icons";
    cutie-sound-theme = dataPkg "cutie-sound-theme" "sounds" "sounds";

    libcutiestore = mkCutie "libcutiestore" { };
    libatmosphere = mkCutie "libatmosphere" {
      deps = [ libcutiestore ];
      extraPostPatch = ''
        substituteInPlace src/atmosphere.h \
          --replace-fail /usr/share/atmospheres ${atmospheres}/share/atmospheres
      '';
    };
    qml-module-cutie = mkCutie "qml-module-cutie" { deps = [ libatmosphere ]; };
    libcutiedesktopfileparser = mkCutie "libcutiedesktopfileparser" { };
    libcutiefeedback = mkCutie "libcutiefeedback" { };
    libcutiemodem = mkCutie "libcutiemodem" { };
    libcutienetworking = mkCutie "libcutienetworking" { };
    libcutienotification = mkCutie "libcutienotification" { };
    libcutievolume = mkCutie "libcutievolume" { deps = [ libpulseaudio ]; };

    qt6-foreign-toplevel-management = mkCutie "qt6-foreign-toplevel-management" { };
    qt6-output-power-management = mkCutie "qt6-output-power-management" { };
    qt6-screencopy = mkCutie "qt6-screencopy" { };
    libcutiewlc = mkCutie "libcutiewlc" {
      deps = [
        qt6-foreign-toplevel-management
        qt6-screencopy
      ];
    };
    qml-module-cutiewlc = mkCutie "qml-module-cutiewlc" {
      deps = [
        libcutiewlc
        qt6-output-power-management
      ];
    };

    # The QML modules the shell apps import at run time
    qmlModules = [
      qml-module-cutie
      libcutiestore
      libcutiedesktopfileparser
      libcutiefeedback
      libcutiemodem
      libcutienetworking
      libcutienotification
      libcutievolume
      qml-module-cutiewlc
      qt6.qtmultimedia
      qt6.qtsvg
      qt6.qtsensors
    ];

    cutie-wlc = mkCutie "cutie-wlc" {
      qtDeps = [ wayland-protocols ];
      extraPostPatch = ''
        substituteInPlace src/cutie-wlc.cpp \
          --replace-fail /usr/libexec/feedbackd ${feedbackd}/libexec/feedbackd
      '';
    };
    cutie-home = mkCutie "cutie-home" {
      qtDeps = [ kdePackages.layer-shell-qt ] ++ qmlModules;
      extraPostPatch = ''
        substituteInPlace src/main.cpp \
          --replace-fail '"/usr/share/icons"' '"/run/current-system/sw/share/icons"'
      '';
    };
    cutie-panel = mkCutie "cutie-panel" {
      qtDeps = [
        kdePackages.layer-shell-qt
        systemdLibs
      ]
      ++ qmlModules;
    };
    cutie-launcher = mkCutie "cutie-launcher" { qtDeps = qmlModules; };
    cutie-keyboard = mkCutie "cutie-keyboard" {
      qtDeps = [ kdePackages.layer-shell-qt ] ++ qmlModules;
    };
    cutie-settings = mkCutie "cutie-settings" { qtDeps = qmlModules; };

    # Everything the session needs, on one PATH
    cutie-shell = symlinkJoin {
      name = "cutie-shell";
      paths = [
        cutie-wlc
        cutie-home
        cutie-panel
        cutie-launcher
        cutie-keyboard
        cutie-settings
        atmospheres
        cutie-icon-theme
        cutie-sound-theme
      ];
    };
  }
)
