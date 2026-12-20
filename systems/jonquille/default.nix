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
    users.tristantrad = {
      isNormalUser = true;
      uid = 2002;
      shell = pkgs.bashInteractive;
      openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDLPHFjBvIZrNOgTNmMwdVNTcxk6s+n7qGYqTpO1+MAb tristantrad@tristantrad"
      ];
    };
    users.guillaume = {
      isNormalUser = true;
      shell = pkgs.bashInteractive;
      home = "/var/empty";
      createHome = false;
      openssh.authorizedKeys.keys = [
        # helium
        "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVAp8UAYVybPwykG08bhDFfeRyyPGhArLcEKMGqcklUUBiVExyDc6rzbZeLuTy5frnAH8BuaSMP36FF3Vu0rHowD8P2bYic2yMht0CLfuz12wn4OIfn4dcivJaD8mfeIlZeJIGTyy2ywbjjqV4afzxhtLvKV42L84cbloJF/srKhx2YTf2F5Nr90gIGhJx5rf703WNl1MEJQ5Agt7fHYisJZNOKKBDQg1ETz48yyZl90zfXsWL2u4fuQZ17cCWKcbd/9izAHZFvDnQiI7XlBiu3MS+Hptq+zFM06Qx9xSKFhI1f1cBZEj0UyQzQAEI2oLRch7Frtg04XByn7Ls6mrlY8cM43p1kUfv3e6c7ihkcaOeRFAKBjtWi345AAsG1dJpnutFdhJIZW9AOKU/0AfzsW7doKe2bW4oGLd0sRCiBzBhUOBRzawgS3ULXVTPqsrOa6vD1YfgSnLASpnO3K6Yhb53PPsDH7rSgEmPtMt3463u+g4fDRi99prWaV+vS9ATcfxuYj6pgRhItxt+ZvC8ggbYm4znUtGJDm4fXbmp//D/pYgQQGbbnCNiHU/RMwVB8kxEKkoz7mu4+b73TaIOBh1e3tOf5mvgAYMbW8I2ZcUGxAIE+IoI+NGC9LzIWkliX9BXfg71FNHFS14SfkjUZU99lBstwxVzOCyHzrqtNBAT2jTJgF1dASRt2xZUH41LcUjiP0NNH7kPoDnLRHKIiCLHysLnHlZRUJf+Sa7r01CnNLljmcYK3jrFhNjnPQj62PCygu/07mWScbWVsoQnGpqbD8RvnYEh2cnDbBGmQyNxvplj/bCtO60jLTxIt4qehbQIlgwtdlvn6oGCgA1GcdYXYabOEpZsR3VeqcHD0oGGN2pdBlINBoQSuBRDNsBLUPSPlPegbycRTwR6r/BRn0bv4+CxUPfN0UkW2CdBA5EoqJ4bmukQ5uhxNbodafbZfEQmwXa7q1a0HaLKBaiQ91Fc7wxCZhNvVVEeONdedG1ZbKmFsH9Ym0IruRakl3CpKN/X7gtEE8kuig3bfshXDRCjhh3DPdbUeaiON3k4+c6I5rIA5ofJwbVJO3w1CPQyIurjNZqW/RdtgSA26EMHlQgB/iZQyIvIT6SdLDQSPlWPa5LAmR6OVHbcEGk6Ge5W1UGXu19uj9I7GZ2Kp7cyhI+xZiN2W1aYCCGcV734LsJV9Ek63fFWrqok21VvNJ3ff+HKuPQ1wYzg8wsnql9hu7EWQ4vQ9qFsOzwuVDyuzlK7QZPHN8Km36jcUuVl900bfGdyH5JwWiXnzp2DPedFAwZVpwYeK2nbmmNOdNgHjEqUOnuz1lb1PWHidkDZM6qPAuh4mgN4Ek07+gUUGfmYWqBBC5M9a4E9xtRGtmXjhazWDcd7ApZaBTdHPaN6JwwTwXND2ONMWw1IAvvz8S3GU10pPUdLdLS1meD4u5agGaKmRZ/byTWiLNz38es29LMl67m22poKNihttBZ7Q7SnbDMJfvzZVomCBs+34r44iMna49eOgvYMjicBoKdkDSNavbbjB/TdWuJDHi+5DsUJBAe5LoO355tS7yJjrresT3HwQ0kopN32zXwAOyMQZVg7HKugPD4FgI06L4e+cuUD80I1mGphjD+H8xjesmN+i5t7TeU+JNUP5FZgp6b+zcs6Or2UnB4RL6OlUXtW2LlTAn78O5zH6+1LMEZD71KNn/xIUXWhrFFgDU9gNTnPZ9+9UUmZaJAMAkkBh01t/dTaipJF6kiLyVYeZPoygvG0bzFkL0SLSKznNfAi694+5yv8b flashonfire@helium"
        # lithium
        "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVAL/WH7iU0K83NO9HWgOZ9+Uu1QEJE0DaBuD2ocv4+qMw5dxhaTaxRBT+ymuH06TmC21qELx1KlXJ1wBaRjy7iVAExlb7K349LF3zbXWJrctzvc2pHU+dEOEyj0ycKEKPa32A635ja2i7w7y+PdaTb7Pn4s2phDVnG49xkgw5SYPuHZpwbbHRiiDRLiaB6o23oxO1pKkR+LMkKGpUsF9xZi1iYvxSIMaN7R3hmwPemM79lpL025VcOsyDv0G/Puij5uXz6s6IQlgh2xee1YdBurUr0HTp31yLiJ6y2yWOXZxZrGvM5QzmDCqAsX2joURAm3T8S3Xvoi0KV3iRj69mvxBwgc9Ju9aF8YhGmgciJUihU+YJZ4jd5h0XT1Qe1QDq+ypS6L5/+Uzr4cHXDp0nyzML9WobsCBbRUvt9HRO0iQbM+6EgU6J76glc8fCqaJ5XKkFL+EXwoEMxcNpki+i9+gQkqXz7JEoBYGrbS+kt4qYJq8UOFaIMRkRkkYRFfyB4JiIfX11XrKSp58sGbpBKOHzoQaGF8uvnQNbXtBBQQBZhSHYQxbRsbQk2S/yjloK0F22AV6TMUNVtiHxBRaLQXGXOA7eriy4AVg695N89JcCflDrP7guWd1EZM4cXk+o3f7Vypmm0z/9l2LHypetmu7r2AsHjjYRrKvMY/qhR7AHlY9gAfIYpVH4PASbYinYxx21ESdp/ACx7epXQh1GD7W1+P06Cc10L/K2IxbEgNQhNW7pM22ZNL/T3R2Sew2MZdi1i2BxjvfCBpWyPV5Fq6iGl4mu74+bk012i83X0qotEDulhz6u0debP2vCCR4Ej1mnob83lfE6lplw7152dK2IGVDQrBwUAH3Pl18xbNGjkSmequhXNvWkhekzl1yHLGMjN139Tls9kb6BBNBiBA2UVf3gDg0ihXLegdvBx+WaBt6UBHDwG+QnBABWgfNBQDh3cP/HPSVcGwloIZUQ20AeMvw5H7VyBerw0nNqv9tIRvaLiz55GHL0PHQzMKtM3TKVbnX7VfR7V6dCSfG9kJR/SH99opa5dWubxnmMbc2t9jTlwxnqQVpiqu1C92Q2VjFdzzhSAoHOsKiDDrvDyOWInPoMmblJk4ZuuNV2CZl/dCQH+8OR7AmjkRYhgHZ2mWiYTLNaxbgtZ049Me9C8AS4Szdztc7ZUJnrhRwkf61f5AomZaw39XhaEB7OqtWKxG3klzsu89n4rk4aGDoy1fF4+oQKWqGrP8ZnckeBvppTnjHxbxmNW0EEfQkTuGzJLgB0rQvw7Y8ZfNZqEZbNDQ7KzTB7sUj1efdKpuJc7Ag9hJWzJaJo0bI6cI2RAbCpGZBCil1SDPH5tHqzpOS5Qq8wUhUaGPUxGnkzarkeZ327v4OGQrV+x7DBmlz+1LRxN8LWRkmoRtK2F2sFDpVTL1Ft1sWk91epbFV5TIOUY5F7tKoMMu0YuFENyJuj7PYfJNb7rBQDHA+LNAIY9AYV2MXNEZIFRuE08xKANTD8UV/W6x7Y0Kq0uM3naHpcT5rMNRxdq9yVGrnbjEao4cllZAwri3R7VEdh7ySjgCxUieANSOtrNjrHeLBIpLI4dKkq4Pw3KYNLLl3+2+uiaeAzqMWCmo/zkwi8MjHWlzCXSjwAADzJkB94j+KLuXi7roHlWHsrnzErWk8LBu2EEdZBNfAo3dYvZcUYRF7mzdiohLf6NVUSpfuxo5NPNaXKT04SuprAhCxAXK39UUGSl65ERvn8vIiLCLzL1S5FScp/7nn02QLY4xemDwlSgj2UPK0B+ syncoid@lithium"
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
        Match User tristantrad
            AuthenticationMethods publickey
            MaxSessions 0
            AllowTcpForwarding local
            PermitOpen 10.20.0.11:22 10.20.0.12:22 10.20.0.13:22 10.20.0.21:22 10.20.0.22:22
            AllowStreamLocalForwarding no
            AllowAgentForwarding no
            X11Forwarding no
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
