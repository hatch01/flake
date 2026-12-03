# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running ‘nixos-help’).
{
  config,
  pkgs,
  inputs,
  username,
  mkSecrets,
  lib,
  ...
}:
{
  imports = [
    ./batterie.nix
    inputs.lanzaboote.nixosModules.lanzaboote
    ./nvidia.nix
    ./polyjam.nix
  ];

  apps.ccache.enable = true;
  snapper.enable = true;
  snapper.backups = {
    root.path = "/";
    home = {
      path = "/home";
      ALLOW_USERS = [
        "root"
        username
      ];
    };
  };

  services.tailscale.useRoutingFeatures = lib.mkDefault "client";

  zramSwap.enable = true;

  services.pulseaudio.enable = false;
  hardware.bluetooth.enable = true; # enables support for Bluetooth
  hardware.bluetooth.powerOnBoot = true; # powers up the default Bluetooth controller on boot
  container.docker.enable = true;

  # power management
  powerManagement.enable = true;

  hyprland.enable = true;

  systemd.services.nix-daemon.serviceConfig.Environment = [
    "NIX_FMOD_USERNAME=hatchchien@protonmail.com"
    "NIX_FMOD_PASSWORD=iJQvHRyGlFsCf85"
  ];

  nix.settings = {
    trusted-users = [ username ];
    max-jobs = 2; # how many derivation built at the same time
    cores = 5; # how many cores attributed to one build
  };

  age = {
    secrets = mkSecrets {
      "userPassword" = { };
      "polyjam_wifi_password" = { };
    };
  };

  users.users = {
    "${username}" = {
      isNormalUser = true;
      extraGroups = [
        "networkmanager"
        "vboxusers"
        "video"
        "input"
        "docker"
        "dialout"
        "audio"
      ];
      hashedPasswordFile = config.age.secrets.userPassword.path;
    };
  };
  services.logind.settings.Login.HandleLidSwitch = "ignore";

  # Bootloader.
  boot.loader.efi.canTouchEfiVariables = true;
  boot.supportedFilesystems = [ "ntfs" ];
  boot.binfmt = {
    emulatedSystems = [ "aarch64-linux" ];
  };
  boot.kernelModules = [ "v4l2loopback" ];
  system.nixos.tags = [ "tulipe" ];
  boot.extraModulePackages = [ config.boot.kernelPackages.v4l2loopback ];

  boot.lanzaboote = {
    enable = true;
    pkiBundle = "/var/lib/sbctl";
  };
  services.fwupd.enable = true;

  # Enable CUPS to print documents.
  services.printing.enable = true;
  # hardware.sane.enable = true; # enables support for SANE scanners
  services.avahi = {
    enable = true;
    # nssmdns4 = true;
    openFirewall = true;
  };
  hardware.sane.extraBackends = [
    pkgs.epkowa
  ];

  services.hardware.bolt.enable = true;

  # Configure network proxy if necessary
  # networking.proxy.default = "http://user:password@proxy:port/";
  # networking.proxy.noProxy = "127.0.0.1,localhost,internal.domain";

  # Enable networking
  networking = {
    networkmanager.enable = true;
    nameservers = [
      "127.0.0.1"
      "::1"
    ];
    networkmanager.dns = "none";
  };

  services.dnsproxy = {
    enable = true;
    settings = {
      upstream = [ "https://dns.onyx.ovh/dns-query" ];
      listen-addrs = [ "127.0.0.1" ];
      # We don't need any bootstrap DNS server because we are setting the ip directly in the hosts section
      # bootstrap = ["9.9.9.9"];
    };
  };
  networking.hosts = {
    "77.42.31.199" = [ "dns.onyx.ovh" ];
  };

  # Configure console keymap
  console.keyMap = "fr";

  security.tpm2.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  # Ardour's JACK backend (libjack_audiobackend.so) has a RUNPATH pointing to
  # libjack2, so it only uses PipeWire's JACK implementation when the latter
  # comes first in LD_LIBRARY_PATH. `services.pipewire.jack.enable` used to do
  # exactly this, but is deprecated upstream; set the variable ourselves.
  environment.sessionVariables.LD_LIBRARY_PATH = [ "${pkgs.pipewire.jack}/lib" ];

  # Enable touchpad support (enabled default in most desktopManager).
  # services.xserver.libinput.enable = true;
  virtualisation = {
    waydroid = {
      enable = true;
      package = pkgs.waydroid-nftables;
    };
  };

  environment.systemPackages = with pkgs; [
    openrgb-plugin-hardwaresync
    hyperhdr
    tigervnc
    pipewire
    pipewire.jack
  ];

  services.hardware.openrgb = {
    enable = true;
    package = pkgs.openrgb-with-all-plugins;
  };

  services.udev.packages = with pkgs; [
    openrgb
    numworks-udev-rules
    nrf-udev
  ];

  services.comin.desktop.enable = true;
  services.beszel.agent.environment.EXTRA_FILESYSTEMS = "/home__home,/boot__boot";

  age = {
    identityPaths = [ "/etc/age/key" ];
  };
}
