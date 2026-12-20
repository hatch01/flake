{
  lib,
  config,
  pkgs,
  username,
  stateVersion,
  inputs,
  mkSecrets,
  hostNames,
  ...
}:
let
  inherit (lib) mkDefault;
in
{
  imports = [
    (lib.mkAliasOptionModule [ "hm" ] [ "home-manager" "users" username ])
    (lib.mkAliasOptionModule [ "hmr" ] [ "home-manager" "users" "root" ])
    ./age-derived.nix
    ./age-generators.nix
    ../apps
  ];

  options = {
    hma = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      description = "Home Manager configuration for all users";
    };
  };

  config = {
    atop.enable = mkDefault true;
    neovim.enable = mkDefault true;
    container.enable = mkDefault true;
    nix-related.enable = mkDefault true;
    gitConfig.enable = mkDefault true;
    zshConfig.enable = mkDefault true;
    beszel.agent.enable = mkDefault true;
    comin.enable = mkDefault true;

    environment.persistence."/persistent".enable = mkDefault false;

    nix = {
      # package = pkgs.lix;
      extraOptions = ''
        !include ${config.age.secrets.githubToken.path}
      '';
      channel.enable = false;
      registry = {
        n.flake = inputs.nixpkgs;
      };
      package = pkgs.nixVersions.latest;
      settings = {
        download-buffer-size = 524288000;
        nix-path = [ "nixpkgs=${inputs.nixpkgs}" ];
      }
      // (import ../flake.nix).nixConfig;
    };

    nixpkgs = {
      config = {
        allowUnfree = true;
        # allowUnfreePredicate =
        #   pkg:
        #   let
        #     name = lib.getName pkg;
        #   in
        #   lib.hasInfix "tensorrt" name
        #   || builtins.elem name [
        #     # pkg:
        #     # builtins.elem (lib.getName pkg) [
        #     # vscode
        #     "vscode"
        #     "vscode-extension-github-copilot"
        #     "vscode-extension-github-copilot-chat"
        #     "vscode-extension-MS-python-vscode-pylance"
        #     "vscode-extension-ms-vscode-cpptools"
        #
        #     # intellij
        #     "intellij-idea"
        #     "pycharm"
        #     "clion"
        #     "rust-rover"
        #     "phpstorm"
        #     "datagrip"
        #
        #     # scanner
        #     "iscan"
        #     "iscan-gt"
        #     "iscan-data"
        #     "iscan-gt-f720-bundle"
        #     "iscan-nt-bundle"
        #     "iscan-gt-s650-bundle"
        #     "iscan-gt-s80-bundle"
        #     "iscan-v330-bundle"
        #     "iscan-v370-bundle"
        #     "iscan-perfection-v550-bundle"
        #     "iscan-gt-x820-bundle"
        #     "iscan-gt-x750-bundle"
        #     "iscan-gt-x770-bundle"
        #     "iscan-gt-s600-bundle"
        #
        #     #gaming
        #     "steam"
        #     "steam-run"
        #     "steam-unwrapped"
        #     "steam-original"
        #     "libsciter"
        #     "parsec-bin"
        #
        #     #others
        #     "geogebra"
        #     "spotify"
        #     # Nvidia related things
        #     "nvidia-x11"
        #     "nvidia-settings"
        #     "nvidia-persistenced"
        #     "cuda-merged"
        #     "cuda_cuobjdump"
        #     "cuda_gdb"
        #     "cuda_nvcc"
        #     "cuda_nvdisasm"
        #     "cuda_nvprune"
        #     "cuda_cccl"
        #     "cuda_cudart"
        #     "cuda_cupti"
        #     "cuda_cuxxfilt"
        #     "cuda_nvml_dev"
        #     "cuda_nvrtc"
        #     "cuda_nvtx"
        #     "cuda_profiler_api"
        #     "cuda_sanitizer_api"
        #     "cudnn"
        #     "libcublas"
        #     "libcufft"
        #     "libcurand"
        #     "libcusolver"
        #     "libnvjitlink"
        #     "libcusparse"
        #     "libnpp"
        #     "libXNVCtrl"
        #     "blender" # only because of cuda
        #     "sforzando"
        #
        #     # server
        #     "corefonts"
        #
        #     "nrf-udev"
        #     "iscan-ds"
        #     "virtualbox-extpack"
        #   ];
        #
        permittedInsecurePackages = [
          "olm-3.2.16"
          "mbedtls-2.28.10"
          "jitsi-meet-1.0.8792"
          "python3.14-ecdsa-0.19.2"
          "electron-39.8.10"
          "electron-40.10.5"
        ];
      };
      overlays = [
        (final: prev: {
          ardour = (
            prev.ardour.overrideAttrs (old: {
              stdenv = final.ccacheStdenv;
              patches = (old.patches or [ ]) ++ [
                (prev.fetchpatch {
                  # enable midi control for plugin bypasses
                  url = "https://github.com/Ardour/ardour/pull/1111.patch";
                  hash = "sha256-0YJOgHe+GgdpJVpEKKmqClp5WGvCUy/Ah0/UxrYE/Cs=";
                })
              ];
            })
          );
          btop = (
            prev.btop.overrideAttrs (old: {
              stdenv = final.ccacheStdenv;
              patches = (old.patches or [ ]) ++ [
                (prev.fetchpatch {
                  url = "https://github.com/aristocratos/btop/compare/v1.4.8...hatch01:btop:sort-diskio-stable.patch";
                  hash = "sha256-bzAoDKvG9S9llZJocQkRder3HkjZTFnPl467qVdtWno=";
                })
              ];
            })
          );
          # Hydrascale writes only tailnet-prefixed names to /etc/hosts (e.g.
          # `onyx-jonquille`), so host-side `ping jonquille` cannot resolve.
          # Restore the downstream bare-hostname patch that was applied for
          # 1.8.0/1.8.1 but dropped in 1.8.2, and extend it to write full
          # MagicDNS names such as `jonquille.onyx.lan` as well.
          hydrascale = prev.hydrascale.overrideAttrs (old: {
            patches = (old.patches or [ ]) ++ [
              ../patches/hydrascale-hosts-bare-names.patch
              ../patches/hydrascale-publish-dst-local.patch
              ../patches/hydrascale-skip-dns-refresh.patch
            ];
          });
          # Follow system light/dark theme in `zellij terminal` via XDG Desktop Portal
          # (upstream PR #5921) and support background blur on Wayland (upstream PR #6027).
          zellij-unwrapped = prev.zellij-unwrapped.overrideAttrs (
            finalAttrs: old: {
              patchFlags = (old.patchFlags or [ "-p1" ]) ++ [ "-F3" ];
              patches = (old.patches or [ ]) ++ [
                (prev.fetchpatch {
                  url = "https://github.com/zellij-org/zellij/pull/5921.patch";
                  hash = "sha256-7QN2jD3giSm083n0ckFAvUPcqUtGNSfbG8A2a8pn/M0=";
                })
                (prev.fetchpatch {
                  url = "https://github.com/zellij-org/zellij/pull/6027.patch";
                  hash = "sha256-qUp0YW++YFRt7L/lprXUSMWtXL90/qoQDLOGpQUzDh4=";
                })
              ];
              cargoDeps = final.rustPlatform.fetchCargoVendor {
                inherit (finalAttrs)
                  pname
                  version
                  src
                  patches
                  patchFlags
                  ;
                # nixpkgs-stable still ships 0.46.0, unstable ships 0.46.1.
                hash =
                  if lib.versionAtLeast old.version "0.46.1" then
                    "sha256-LBnGTuNiTfckwu1zyIWnN22bL8Rk8jqQmcIPyrKMReE="
                  else
                    "sha256-oIO2I30d6dxKRwI8faYf+Nu/xTJaudVdV71TE05zB/U=";
              };
            }
          );
        })
      ];
    };

    age = {
      secrets =
        mkSecrets {
          rootPassword = { };
          githubToken = {
            root = true;
          };
          smtpPassword = {
            group = "smtp";
            mode = "440";
            root = true;
          };
        }
        // lib.optionalAttrs config.services.tailscale.enable (mkSecrets {
          tailscale_preauth = { };
        });
      generators = lib.optionalAttrs config.services.tailscale.enable {
        tailscale_preauth = {
          type = "script";
          packages = [
            "openssh"
            "jq"
          ];
          stateful = false;
          description = "Reusable Headscale pre-auth key for ${config.networking.hostName} (user: eymeric, 90d)";
          script = ''
            uid=$(ssh root@cyclamen 'headscale users list -o json' | jq -r '.[] | select(.name == "eymeric") | .id' | head -n1)
            if [ -z "$uid" ]; then
              echo "Could not find Headscale user 'eymeric' on cyclamen" >&2
              exit 1
            fi
            ssh root@cyclamen "headscale preauthkeys create --user $uid --reusable --expiration 90d -o json" | jq -er '.key' | tr -d '\n' > "$OUT_FILE"
          '';
        };
      };
      derived = {
        smtpPasswordEnv = {
          source = null;
          sources.smtp = {
            age = "smtpPassword";
          };
          format = "template";
          template = "SMTP_PASSWORD=@smtp@\n";
          group = "smtp";
          mode = "0440";
        };
      };
    };
    users = {
      groups.smtp = { };
    };

    programs.direnv = {
      enable = true;
      loadInNixShell = true;
      enableZshIntegration = true;
      enableBashIntegration = true;
      nix-direnv.enable = true;
    };

    programs.nix-index-database.comma.enable = true;

    boot.supportedFilesystems = [ "sshfs" ];

    system.stateVersion = stateVersion;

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

    # Configure keymap in X11
    services.xserver.xkb = {
      layout = "fr";
      variant = "";
    };

    home-manager = {
      useGlobalPkgs = true;
      useUserPackages = true;
      backupFileExtension = "backup";
    };

    # Apply homemanager All (hma) to username and root (hm and hmr)
    hm = config.hma // {
      home = (config.hma.home or { }) // {
        inherit username;
      };
    };
    hmr = config.hma // {
      home = (config.hma.home or { }) // {
        username = "root";
      };
    };

    hma = {
      home = { inherit stateVersion; };
      programs.ssh = {
        enable = true;
        enableDefaultConfig = false;
        settings =
          let
            mkSSHConfig = host: {
              "${host}" = {
                HostName = host;
                User = "root";
                ForwardAgent = true;
              };
              "${lib.toLower (lib.substring 0 1 username)}${host}" = {
                HostName = host;
                User = username;
                ForwardAgent = true;
              };
            };
          in
          { } // builtins.foldl' (acc: host: acc // mkSSHConfig host) { } hostNames;
      };
    };

    environment = {
      systemPackages =
        with pkgs;
        let
          inherit (pkgs.stdenv.hostPlatform) system;
        in
        [
          inputs.agenix.packages.${system}.default
          wget
          tealdeer
          sbctl
          just
          killall
          nix-index
          nix-output-monitor
          dix
          hyfetch
          zip
          unzip
          file
          which
          tree
          iotop # io monitoring
          nmon
          iftop # network monitoring
        ];
    };
    services.tailscale = {
      enable = mkDefault true;
      authKeyFile = mkDefault config.age.secrets.tailscale_preauth.path;
      extraUpFlags = mkDefault [ "--login-server=https://${config.headscale.domain}" ];
      # Allow the user to run `tailscale` commands (and the systray) without root.
      extraSetFlags = [ "--operator=${username}" ];
      package = pkgs.tailscale.overrideAttrs (oa: {
        doCheck = false;
      });
    };

    security.sudo-rs = {
      enable = mkDefault true;
      extraConfig = "Defaults targetpw";
      extraRules = [
        {
          users = [ "ALL" ];
          commands = [ "SETENV: ALL" ];
        }
      ];
    };

    programs.msmtp = {
      enable = mkDefault true;
      setSendmail = true;
      defaults = {
        aliases = "/etc/aliases";
        port = 587;
        auth = "plain";
        tls = "on";
        tls_starttls = "on";
      };
      accounts = {
        default = {
          host = "smtp.free.fr";
          passwordeval = "cat ${config.age.secrets."smtpPassword".path}";
          user = "eymeric.monitoring";
          from = "eymeric.monitoring@free.fr";
        };
      };
    };
    environment.etc.aliases.text = ''
      root: eymeric.monitoring@free.fr
    '';

    # Enable the OpenSSH daemon.
    services.openssh.enable = mkDefault true;

    users.users = {
      root = {
        hashedPasswordFile = config.age.secrets.rootPassword.path;
        openssh.authorizedKeys.keys = [
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIG+QyzHE8xVIWrDHZTf0M8mmFNC1tcbIOt+PafD8H4S7"
        ];
      };
      ${username}.isNormalUser = true; # setting the user to normal user even if for server, the user would be completly empty
    };

    services.journald = {
      settings.Journal = {
        SystemMaxUse = "10G";
        SystemKeepFree = "2G";
        SystemMaxFileSize = "64M";
        MaxRetentionSec = "14day";
        Compress = true;
      };
    };
  };
}
