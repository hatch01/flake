{ workstationApps ? true }:
{
  inputs,
  pkgs,
  lib,
  ...
}:
let
  inherit (lib) mkDefault;
in
{
  imports = [
    ./wifi.nix
    inputs.bootvine.nixosModules.default
  ];

  # Live dependency tree of systemd jobs on the boot console.
  services.bootvine = {
    enable = mkDefault true;
  };

  # kmscon on every virtual terminal, with a truecolor Nerd Font console.
  services.kmscon = {
    enable = true;
    useXkbConfig = true;
    config = {
      font-name = "JetBrainsMono Nerd Font Mono";
      # Catppuccin Mocha; bootvine draws with the terminal's 16 colours.
      palette = "custom";
      palette-black = "69,71,90";
      palette-red = "243,139,168";
      palette-green = "166,227,161";
      palette-yellow = "249,226,175";
      palette-blue = "137,180,250";
      palette-magenta = "245,194,231";
      palette-cyan = "148,226,213";
      palette-light-grey = "186,194,222";
      palette-dark-grey = "88,91,112";
      palette-light-red = "243,139,168";
      palette-light-green = "166,227,161";
      palette-light-yellow = "249,226,175";
      palette-light-blue = "137,180,250";
      palette-light-magenta = "245,194,231";
      palette-light-cyan = "148,226,213";
      palette-white = "166,173,200";
      palette-background = "30,30,46";
      palette-foreground = "205,214,244";
    };
  };

  # Official Tailscale systray (started with the graphical session).
  hm.services.tailscale-systray.enable = mkDefault true;

  # apps enabling
  plasma.enable = mkDefault true;

  # dev
  dev.enable = mkDefault true;
  dev.androidtools.enable = mkDefault true;
  jetbrains.enable = mkDefault false;
  vscode.enable = mkDefault true;
  neovim.enable = true;
  neovim.nvchad.enable = workstationApps;
  zshConfig.enableFull = workstationApps;
  hma.programs.zellij.enable = lib.mkIf (!workstationApps) (lib.mkForce false);
  yazi.enable = true;

  # office
  libreoffice.enable = mkDefault true;
  onlyofficeDesktopEditor.enable = mkDefault true;
  ghostwriter.enable = mkDefault true;
  cloud-storage.enable = mkDefault true;

  # keepassxc
  keepassxc.enable = mkDefault true;
  keepassxc.autostart = mkDefault true;

  social.enable = mkDefault workstationApps;

  espanso.enable = false;
  homebank.enable = mkDefault true;
  container.distrobox.enable = mkDefault true;
  vm.enable = mkDefault true;
  kdeconnect.enable = mkDefault true;
  konsole.enable = mkDefault true;

  multimedia.enable = mkDefault true;
  multimedia.editing.enable = mkDefault true;
  multimedia.audio.enable = mkDefault true;
  thunderbird.enable = mkDefault workstationApps;
  # ollama.enable = mkDefault true;

  gaming.enable = mkDefault true;
  # remotePlay.enable = false # enabled by default if gaming.enable is true
  # steam = {
  #   enable = false # enabled by default if gaming.enable is true
  #   gamescopeSession.enable = false # enabled by default if steam.enable is true
  #   protonup.enable = false # enabled by default if steam.enable is true
  # };
  # gamemode.enable = false # enabled by default if gaming.enable is true
  minecraft.enable = false; # enabled by default if gaming.enable is true
  # winetools.enable = false # enabled by default if gaming.enable is true
  # heroic.enable = false # enabled by default if gaming.enable is true

  basic-tools.enable = mkDefault workstationApps;
  bitcoin.client.enable = mkDefault workstationApps;
  office.enable = mkDefault workstationApps;
  yubikey.enable = mkDefault true;

  home-manager.sharedModules = with inputs; [ plasma-manager.homeModules.plasma-manager ];

  programs.nix-ld.enable = true;

  fonts.packages = with pkgs.nerd-fonts; [
    hack
    jetbrains-mono
  ];

  # programs.ssh = {
  #   extraConfig = ''
  #     Host *
  #       IdentityFile /home/${username}/.ssh/yubikey
  #   '';
  # };

  programs.firefox.enable = true;

  networking.networkmanager.plugins = with pkgs; [
    networkmanager-openconnect
    networkmanager-openvpn
  ];

  environment = {
    systemPackages = with pkgs; [
      (catppuccin-kde.override {
        flavour = [
          "mocha"
          "latte"
        ];
      })
      catppuccin-cursors.mochaDark
      wl-clipboard
      pwvucontrol
    ] ++ lib.optionals workstationApps [
      kdePackages.partitionmanager
      gnome-disk-utility
      kdePackages.kpmcore
      mesa-demos
      appimage-run
      ungoogled-chromium
      tor-browser
      sqlitebrowser
      antares
      kdePackages.yakuake
      kdePackages.ktorrent
    ];
  };
}
