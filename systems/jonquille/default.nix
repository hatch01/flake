# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running ‘nixos-help’).
{
  config,
  base_domain_name,
  pkgs,
  lib,
  ...
}:
{
  imports = [
    ./impermanence.nix
  ];

  apps.ccache.enable = true;
  snapper.enable = true;
  snapper.backups = {
    persistent.path = "/persistent";
    storage.path = "/storage";
  };
  nextcloud.enable = true;
  nextcloud.app_api.enable = false;
  onlyofficeDocumentServer.enable = true;
  homepage.enable = true;
  authelia.enable = true;
  # gitlab.enable = true;
  anubis.enable = true;
  anubis.services = [ "forgejo" ];
  forgejo.enable = true;
  nixCache.enable = true;
  fail2ban.enable = true;
  cockpit.enable = true;
  cockpit.machines = true;
  cockpit.podman = true;
  matrix.enable = true;
  matrix.enableElement = true;
  matrix.elementCall.enable = true;
  matrix.ketesa.enable = true;
  watchtower.enable = true;
  ddclient.enable = true;
  ddclient.domains = [
    "homeserver.${base_domain_name}"
    base_domain_name
  ];
  home_automation.enable = true;
  nginx.enable = true;
  nginx.acme.enable = true;

  librespeed.enable = true;
  music-assistant.enable = true;
  apolline.enable = true;
  lasuite-meet.enable = false;
  restic.enable = true;
  incus.enable = true;
  sslh.enable = true;
  wakapi.enable = true;
  bitcoin.server.enable = true;
  ntfy.enable = true;
  programs.nh.clean.enable = lib.mkForce false;

  # dev tooling: full neovim via nvchad
  neovim.enable = true;
  neovim.nvchad.enable = true;

  # full zsh for this dev host
  zshConfig.enableFull = true;
  yazi.enable = true;

  nginx.nichihachi.enable = true;
  nginx.nichihachi.backendIp = "192.168.1.124";

  boot.loader.timeout = 1;
  boot.kernelPackages = pkgs.linuxPackages;
  boot.supportedFilesystems = [ "zfs" ];
  boot.zfs.forceImportRoot = false;
  boot.zfs.extraPools = [ "zbackup" ];
  networking.hostId = "0ff40c1c";
  # raw-received datasets have keylocation=prompt
  boot.zfs.requestEncryptionCredentials = false;

  # prune lithium backups here, the source can't destroy snapshots
  services.sanoid = {
    enable = true;
    templates.lithium = {
      autosnap = false;
      autoprune = true;
      hourly = 48;
      daily = 15;
      monthly = 3;
    };
    datasets."zbackup/lithium" = {
      useTemplate = [ "lithium" ];
      recursive = true;
    };
  };
  services.zfs.autoScrub = {
    enable = true;
    interval = "monthly";
    pools = [ "zbackup" ];
  };

  boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

  age.identityPaths = [ "/persistent/key" ];

  services.mail.sendmailSetuidWrapper.enable = true;

  security.polkit.enable = true;
  services.fwupd.enable = true;

  services.earlyoom.enable = true;

  # Bootloader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # Enable Tailscale routing features for exit node (IP forwarding & sysctl)
  services.tailscale.useRoutingFeatures = "server";

  # btrfs
  services.btrfs.autoScrub = {
    enable = true;
    fileSystems = [ "/storage" ];
    interval = "weekly";
  };

  # Notifications email pour les scrubs btrfs
  systemd.services."btrfs-scrub-storage-notify" = {
    description = "Send email notification for btrfs scrub on /storage";
    serviceConfig.Type = "oneshot";
    path = [ pkgs.btrfs-progs ];
    script = ''
      if systemctl is-failed "btrfs-scrub-storage.service" >/dev/null 2>&1; then
        STATUS="FAILED"
      else
        STATUS="SUCCESS"
      fi

      SCRUB_STATUS=$(btrfs scrub status /storage 2>&1 || echo "Unable to get scrub status")

      {
        echo "To: root"
        echo "Subject: btrfs scrub $STATUS on /storage"
        echo ""
        echo "btrfs scrub on /storage completed with status: $STATUS"
        echo ""
        echo "Details:"
        echo "$SCRUB_STATUS"
      } | ${lib.getExe config.programs.msmtp.package} -t
    '';
  };

  systemd.services."btrfs-scrub-storage" = {
    unitConfig = {
      OnSuccess = "btrfs-scrub-storage-notify.service";
      OnFailure = "btrfs-scrub-storage-notify.service";
    };
  };

  services.postgresql.dataDir = "/storage/postgresql/${config.services.postgresql.package.psqlSchema}";

  # Enable common container config files in /etc/containers
  virtualisation.containers.enable = true;
  virtualisation = {
    oci-containers.backend = "podman";
    podman = {
      enable = true;

      # Create a `docker` alias for podman, to use it as a drop-in replacement
      dockerCompat = false;

      # Required for containers under podman-compose to be able to talk to each other.
      defaultNetwork.settings.dns_enabled = true;
    };
  };

  # Enable networking
  systemd.network.enable = true;
  networking.interfaces.enp1s0.useDHCP = true;
  networking.useNetworkd = true;
  systemd.network.networks."50-enp1s0" = {
    matchConfig.Name = "enp1s0";
    networkConfig.DHCP = "yes";
    linkConfig.RequiredForOnline = "yes";
  };

  # Set your time zone.
  time.timeZone = "Europe/Paris";

  # Select internationalisation properties.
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

  # Configure console keymap
  console.keyMap = "fr";

  # Define a user account for remote ZFS backups.
  users = {
    mutableUsers = false;
    groups.smtp = { };
    users.guillaume = {
      isNormalUser = true;
      shell = pkgs.bashInteractive;
      home = "/var/empty";
      createHome = false;
      openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIG6q8NKTh/QU83T2LB27iXjnQJLT8XCucKq0LCcGOScD flashonfire@helium"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAlaMjFhp2adUJa89ylHV+rDLj9xBfhTAF7q+QClqj83 flashonfire@beryllium"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAbUVbi9Az9GnBZ5DkSFG418j7o2/iB6Pw6VOGIKrnps flashonfire@bore"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIISrW+LRif7z6LfaCM/2hFZloHeCk63Cr+xl2D+iwbnw syncoid@lithium"
      ];
    };
  };

  services.beszel.agent.environment.EXTRA_FILESYSTEMS =
    "/storage__storage,/boot__boot,/storage/bitcoin__bitcoin";

  # Enable the OpenSSH daemon.
  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "yes";
    };
    extraConfig =
      let
        zfs = config.boot.zfs.package;
        # only the commands syncoid needs, never runs a shell; zfs allow limits what they can do
        zfsBackupWrapper = pkgs.writers.writePython3 "zfs-backup-wrapper" { flakeIgnore = [ "E501" ]; } ''
          import os
          import shlex
          import sys

          BIN = {"zfs": "${lib.getExe zfs}", "zpool": "${lib.getExe' zfs "zpool"}", "ps": "${lib.getExe' pkgs.procps "ps"}", "echo": "${lib.getExe' pkgs.coreutils "echo"}"}
          ALLOWED = {("zfs", c) for c in ("receive", "recv", "send", "list", "get", "hold", "release")} | {("zpool", "get")}
          REDIRECT = {"2>&1": 1, "2>/dev/null": os.open(os.devnull, os.O_WRONLY)}

          args = shlex.split(os.environ.get("SSH_ORIGINAL_COMMAND", ""))
          # syncoid appends redirections meant for a shell
          if args and args[-1] in REDIRECT:
              os.dup2(REDIRECT[args.pop()], 2)

          if args[:1] == ["exit"]:  # syncoid opens its shared connection with it
              sys.exit(0)
          if args[:1] in (["ps"], ["echo"]) or tuple(args[:2]) in ALLOWED:
              os.execv(BIN[args[0]], args)
          sys.exit(f"Access denied: {shlex.join(args)}")
        '';
      in
      ''
        Match User guillaume
            ForceCommand ${zfsBackupWrapper}
            PermitTTY no
            PasswordAuthentication no
            AllowTCPForwarding no
            X11Forwarding no
            AllowAgentForwarding no
            AllowStreamLocalForwarding no
      '';
  };

  nix.settings = {
    # equals max 10 core for building
    max-jobs = 2;
    cores = 5;
  };

  nix.optimise.automatic = true;
  nix.optimise.dates = [ "03:45" ]; # Optional; allows customizing optimisation schedule

  nix.extraOptions = ''
    !include ${config.age.secrets.githubToken.path}
  '';
}
