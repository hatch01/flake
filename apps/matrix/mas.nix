{
  config,
  lib,
  mkSecrets,
  base_domain_name,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf mkOption;
in
{
  imports = [ ];

  options = {
    matrix.mas = {
      enable = mkEnableOption "enable matrix";
      port = mkOption {
        type = lib.types.int;
        default = 8089;
        description = "The port on which the MAS will listen";
      };
      port2 = mkOption {
        type = lib.types.int;
        default = 8083;
        description = "The port on which the MAS will listen for internal requests";
      };
      domain = mkOption {
        type = lib.types.str;
        default = "auth.${config.matrix.domain}";
        description = "The domain of the MAS instance";
      };
    };
  };

  config = mkIf config.matrix.mas.enable {
    age = {
      secrets = mkSecrets {
        "mas_encryption" = { };
        "mas_ERoVDasMln" = { };
        "mas_Say3DRq9iv" = { };
        "mas_g38dzwm5Ug" = { };
        "mas_vIIeN3Ao1A" = { };
      };
      derived = {
        "mas_authelia_secret" = {
          salt = "oidc-mas";
          len = 64;
        };
        "mas_matrix_secret" = {
          salt = "mas-matrix-secret";
          len = 64;
          owner = "matrix-synapse";
          mode = "0440";
        };
      };
      generators = {
        "mas_encryption" = {
          type = "hex";
          length = 32;
          stateful = true;
          description = "MAS database encryption key (32 bytes / 64 hex chars)";
        };
        "mas_ERoVDasMln" = {
          type = "script";
          packages = [ "openssl" ];
          stateful = true;
          description = "MAS RSA 2048 signing key ERoVDasMln";
          script = ''openssl genrsa 2048 2>/dev/null > "$OUT_FILE"'';
        };
        "mas_Say3DRq9iv" = {
          type = "script";
          packages = [ "openssl" ];
          stateful = true;
          description = "MAS EC P-256 signing key Say3DRq9iv";
          script = ''openssl ecparam -name prime256v1 -genkey -noout 2>/dev/null > "$OUT_FILE"'';
        };
        "mas_g38dzwm5Ug" = {
          type = "script";
          packages = [ "openssl" ];
          stateful = true;
          description = "MAS EC P-384 signing key g38dzwm5Ug";
          script = ''openssl ecparam -name secp384r1 -genkey -noout 2>/dev/null > "$OUT_FILE"'';
        };
        "mas_vIIeN3Ao1A" = {
          type = "script";
          packages = [ "openssl" ];
          stateful = true;
          description = "MAS EC secp256k1 signing key vIIeN3Ao1A";
          script = ''openssl ecparam -name secp256k1 -genkey -noout 2>/dev/null > "$OUT_FILE"'';
        };
      };
    };

    systemd.services.matrix-authentication-service.restartTriggers = [
      config.age.derived.mas_matrix_secret.restartTrigger
      config.age.derived.mas_authelia_secret.restartTrigger
      config.age.secrets.mas_encryption.file
      config.age.secrets.mas_ERoVDasMln.file
      config.age.secrets.mas_Say3DRq9iv.file
      config.age.secrets.mas_g38dzwm5Ug.file
      config.age.secrets.mas_vIIeN3Ao1A.file
    ];

    services.matrix-authentication-service = {
      enable = true;
      credentials."matrix_secret" = config.age.derived.mas_matrix_secret.path;
      credentials."authelia_secret" = config.age.derived.mas_authelia_secret.path;
      credentials."encryption" = config.age.secrets.mas_encryption.path;
      credentials."ERoVDasMln" = config.age.secrets.mas_ERoVDasMln.path;
      credentials."Say3DRq9iv" = config.age.secrets.mas_Say3DRq9iv.path;
      credentials."g38dzwm5Ug" = config.age.secrets.mas_g38dzwm5Ug.path;
      credentials."vIIeN3Ao1A" = config.age.secrets.mas_vIIeN3Ao1A.path;
      settings = {
        http = {
          listeners = [
            {
              name = "web";
              resources = [
                { name = "discovery"; }
                { name = "human"; }
                { name = "oauth"; }
                { name = "compat"; }
                { name = "graphql"; }
                { name = "assets"; }
              ];
              binds = [
                { address = "[::]:${toString config.matrix.mas.port}"; }
              ];
              proxy_protocol = false;
            }
            {
              name = "internal";
              resources = [
                { name = "health"; }
              ];
              binds = [
                {
                  host = "localhost";
                  port = config.matrix.mas.port2;
                }
              ];
              proxy_protocol = false;
            }
          ];
          trusted_proxies = [
            "192.168.0.0/16"
            "172.16.0.0/12"
            "10.0.0.0/10"
            "127.0.0.1/8"
            "fd00::/8"
            "::1/128"
          ];
          public_base = "https://${config.matrix.mas.domain}/";
          issuer = "https://${config.matrix.mas.domain}/";
        };
        database = {
          uri = "postgresql://matrix-authentication-service@localhost/mas?host=/run/postgresql";
        };
        email = {
          from = "\"Authentication Service\" <root@localhost>";
          reply_to = "\"Authentication Service\" <root@localhost>";
          transport = "blackhole";
        };
        experimental_features = {
          msc4108_enabled = true;
        };
        passwords = {
          enabled = false;
        };
        matrix = {
          homeserver = base_domain_name;
          endpoint = "http://[::1]:${toString config.matrix.port}/";
          secret_file = "$CREDENTIALS_DIRECTORY/matrix_secret";
        };
        upstream_oauth2 = {
          providers = [
            {
              id = "01H8PKNWKKRPCBW4YGH1RWV279";
              client_secret_file = "$CREDENTIALS_DIRECTORY/authelia_secret";
              human_name = "Authelia";
              issuer = "https://${config.authelia.domain}";
              client_id = "K4XV9roQMaYIgP8X5dE1iSTEWQlIPSQG64m9OCIdzQgWkEMtYyoOsABGVbMPji-bcuEiBTUI";
              token_endpoint_auth_method = "client_secret_basic";
              scope = "openid profile email";
              discovery_mode = "insecure";
              fetch_userinfo = true;
              claims_imports = {
                localpart = {
                  action = "require";
                  template = "{{ user.preferred_username }}";
                };
                displayname = {
                  action = "suggest";
                  template = "{{ user.name }}";
                };
                email = {
                  action = "suggest";
                  template = "{{ user.email }}";
                  set_email_verification = "always";
                };
              };
            }
          ];
        };
        secrets = {
          encryption_file = "$CREDENTIALS_DIRECTORY/encryption";
          keys = [
            {
              kid = "ERoVDasMln";
              key_file = "$CREDENTIALS_DIRECTORY/ERoVDasMln";
            }
            {
              kid = "Say3DRq9iv";
              key_file = "$CREDENTIALS_DIRECTORY/Say3DRq9iv";
            }
            {
              kid = "g38dzwm5Ug";
              key_file = "$CREDENTIALS_DIRECTORY/g38dzwm5Ug";
            }
            {
              kid = "vIIeN3Ao1A";
              key_file = "$CREDENTIALS_DIRECTORY/vIIeN3Ao1A";
            }
          ];
        };
      };
    };

    postgres.initialScripts = [
      ''
        CREATE ROLE "matrix-authentication-service";
        ALTER ROLE "matrix-authentication-service" WITH LOGIN;
        CREATE DATABASE "mas" WITH OWNER "matrix-authentication-service";
      ''
    ];
  };
}
