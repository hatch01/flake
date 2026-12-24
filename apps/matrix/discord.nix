{
  config,
  lib,
  pkgs,
  base_domain_name,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;
in
{
  options = {
    matrix = {
      discord = {
        enable = mkEnableOption "enable matrix";
      };
    };
  };

  config = mkIf config.matrix.discord.enable {
    systemd.services.mautrix-discord.restartTriggers = [
      config.age.secrets.matrix_shared_secret.file
    ];

    services.mautrix-discord = {
      package = pkgs.mautrix-discord.overrideAttrs (
        final: _: {
          version = "0.7.8";
          src = pkgs.fetchFromGitHub {
            owner = "mautrix";
            repo = "discord";
            rev = "v${final.version}";
            hash = "sha256-Lh0nqTLLidQanael88vyI7qUTSzkiYvBOgecl7dwuwY=";
          };
          vendorHash = "sha256-X8+1BEKwIKd24MFOlWSdh4ce6MF0CY1AA7LMkWdYzu0=";
        }
      );
      enable = true;
      registerToSynapse = true;
      environmentFiles = [ config.age.secrets.matrix_shared_secret.path ];
      settings = {
        bridge = {
          public_address = "https://${config.matrix.domain}";
          restricted_rooms = true;
          backfill = {
            forward_limits = {
              initial = {
                dm = 100000;
                channel = 100000;
                thread = 100000;
              };
              missed = {
                dm = 100000;
                channel = 100000;
                thread = 100000;
              };
            };
            max_guild_members = -1;
          };
          displayname_template = "{{ or .GlobalName .Username .ID }} (Discord)";
          permissions = {
            "*" = "relay";
            "${base_domain_name}" = "user";
            "matrix.clement-reniers.fr" = "user";
            "@root:${base_domain_name}" = "admin";
            "@eymeric:${base_domain_name}" = "admin";
          };
          login_shared_secret_map = {
            "${base_domain_name}" = "as_token:$SHARED_AS_TOKEN";
          };
          sync_direct_chat_list = true;
        };
        homeserver = {
          address = "http://localhost:${toString config.matrix.port}";
          domain = base_domain_name;
        };
        encryption = {
          require = false;
          msc4190 = true;
        };
        appservice = {
          database = {
            type = "postgres";
            uri = "postgresql:///mautrix-discord?host=/run/postgresql";
          };
        };
      };
    };
    postgres.initialScripts = [
      ''
        CREATE ROLE "mautrix-discord" WITH LOGIN PASSWORD 'discord';
        ALTER ROLE "mautrix-discord" WITH LOGIN;
        CREATE DATABASE "mautrix-discord" WITH OWNER "mautrix-discord"
          TEMPLATE template0
          LC_COLLATE = "C"
          LC_CTYPE = "C";''
    ];
  };
}
