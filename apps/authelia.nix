{
  lib,
  config,
  mkSecrets,
  pkgs,
  base_domain_name,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkOption
    mkIf
    optionals
    types
    ;
  autheliaInstance = "main";
  mkUserRule =
    {
      appName,
      two_factor ? true,
      groups ? [ ],
    }:
    optionals config."${appName}".enable [
      {
        domain = config."${appName}".domain;
        policy = if two_factor then "two_factor" else "one_factor";
        subject = builtins.concatLists (map (group: [ [ "group:${group}" ] ]) groups);
      }
    ];

  mkOidcHash = client: {
    salt = "oidc-${client}";
    len = 64;
    format = "script";
    runtimeInputs = [
      pkgs.authelia
      pkgs.gawk
    ];
    owner = "authelia";
    group = "authelia";
    script = ''
      authelia crypto hash generate pbkdf2 --password "$(cat "$SECRET_FILE")" | awk '/^Digest:/{printf "%s", $2}' > "$OUT_FILE"
    '';
  };
in
{
  options = {
    authelia = {
      enable = mkEnableOption "enable Authelia";
      domain = mkOption {
        type = types.str;
        default = "authelia.${base_domain_name}";
        description = "The domain of the Authelia instance";
      };
      port = mkOption {
        type = types.int;
        default = 9091;
        description = "The port on which Authelia will listen";
      };
    };
  };

  config = mkIf config.authelia.enable {
    age = {
      secrets =
        let
          cfg = {
            owner = "authelia";
            group = "authelia";
          };
        in
        mkSecrets {
          "authelia/storageKey" = cfg;
          "authelia/authBackend" = cfg;
          "authelia/oAuth2PrivateKey" = cfg;
        };

      derived =
        let
          cfg = {
            owner = "authelia";
            group = "authelia";
          };
        in
        {
          "authelia/jwtKey" = cfg // {
            salt = "authelia-jwt-key";
            len = 64;
          };
          "authelia/oAuth2HmacSecret" = cfg // {
            salt = "authelia-oidc-hmac";
            len = 64;
          };
          "authelia/oidc-headscale-hash" = mkOidcHash "headscale";
          "authelia/oidc-headplane-hash" = mkOidcHash "headplane";
          "authelia/oidc-lasuite-meet-hash" = mkOidcHash "lasuite-meet";
        }
        // lib.optionalAttrs config.nextcloud.enable {
          "authelia/oidc-nextcloud-hash" = mkOidcHash "nextcloud";
        }
        // lib.optionalAttrs config.forgejo.enable {
          "authelia/oidc-forgejo-hash" = mkOidcHash "forgejo";
        }
        // lib.optionalAttrs config.matrix.mas.enable {
          "authelia/oidc-mas-hash" = mkOidcHash "mas";
        };

      generators = {
        "authelia/storageKey" = {
          type = "random";
          length = 64;
          stateful = true;
          description = "Authelia database encryption key (rotating invalidates encrypted DB state)";
        };
        "authelia/oAuth2PrivateKey" = {
          type = "script";
          packages = [
            "authelia"
            "coreutils"
          ];
          stateful = true;
          description = "Authelia OIDC RS256 JWKS private key";
          script = ''
            tmpdir=$(mktemp -d)
            trap 'rm -rf "$tmpdir"' EXIT
            (cd "$tmpdir" && authelia crypto certificate rsa generate >/dev/null 2>&1)
            cp "$tmpdir/private.pem" "$OUT_FILE"
          '';
        };
      };
    };
    users = {
      users.authelia = {
        isSystemUser = true;
        group = "authelia";
        extraGroups = [ "smtp" ];
      };
      groups.authelia = { };
    };

    systemd.services.authelia = {
      after = [ "postgresql.service" ];
    };
    systemd.services."authelia-${autheliaInstance}" = {
      restartTriggers = [
        config.age.secrets."authelia/storageKey".file
        config.age.secrets."authelia/authBackend".file
        config.age.secrets."authelia/oAuth2PrivateKey".file
        config.age.secrets."smtpPassword".file
        config.age.derived."authelia/jwtKey".restartTrigger
        config.age.derived."authelia/oAuth2HmacSecret".restartTrigger
        config.age.derived."authelia/oidc-headscale-hash".restartTrigger
        config.age.derived."authelia/oidc-headplane-hash".restartTrigger
        config.age.derived."authelia/oidc-lasuite-meet-hash".restartTrigger
      ]
      ++ optionals config.nextcloud.enable [
        config.age.derived."authelia/oidc-nextcloud-hash".restartTrigger
      ]
      ++ optionals config.forgejo.enable [
        config.age.derived."authelia/oidc-forgejo-hash".restartTrigger
      ]
      ++ optionals config.matrix.mas.enable [
        config.age.derived."authelia/oidc-mas-hash".restartTrigger
      ];
      environment = {
        # needed to set the secrets using agenix see: https://www.authelia.com/configuration/methods/files/#file-filters
        X_AUTHELIA_CONFIG_FILTERS = "template";
        AUTHELIA_NOTIFIER_SMTP_PASSWORD_FILE = config.age.secrets."smtpPassword".path;
      };
    };

    services = {
      authelia.instances = {
        "${autheliaInstance}" = {
          enable = true;
          package = pkgs.authelia;
          user = "authelia";
          group = "authelia";

          secrets = {
            storageEncryptionKeyFile = config.age.secrets."authelia/storageKey".path;
            jwtSecretFile = config.age.derived."authelia/jwtKey".path;
            oidcHmacSecretFile = config.age.derived."authelia/oAuth2HmacSecret".path;
            oidcIssuerPrivateKeyFile = config.age.secrets."authelia/oAuth2PrivateKey".path;
          };

          settings = {
            theme = "auto";

            default_2fa_method = "webauthn";
            webauthn = {
              disable = false;
              display_name = "Authelia";
              attestation_conveyance_preference = "indirect";
              timeout = "60s";
              selection_criteria.user_verification = "preferred";
            };

            regulation = {
              max_retries = 3;
              find_time = "2m";
              ban_time = "5m";
            };

            totp = {
              disable = false;
              issuer = base_domain_name;
              algorithm = "sha512";
              digits = 6;
              period = 30;
              skew = 1;
              secret_size = 32;
              allowed_algorithms = [
                "SHA512"
                "SHA256"
                "SHA1"
              ];
              allowed_digits = [ 6 ];
              allowed_periods = [ 30 ];
              disable_reuse_security_policy = false;
            };

            # TODO add duo configuration later

            server = {
              disable_healthcheck = true;
              address = "tcp://:${toString config.authelia.port}/";
              endpoints = {
                authz = {
                  auth-request = {
                    implementation = "AuthRequest";
                  };
                };
              };
            };
            log = {
              format = "text"; # for fail2ban better integration
              file_path = "/var/lib/authelia-main/authelia.log";
              keep_stdout = true;
              level = "info";
            };
            storage = {
              postgres = {
                address = "/run/postgresql";
                database = "authelia";
                username = "authelia";
                password = "anUnus3dP@ssw0rd"; # thanks copilot for this beautiful password
              };
            };

            # notifier needed for 2FA and email
            # https://www.authelia.com/configuration/notifications/introduction/
            notifier = {
              disable_startup_check = true;
              smtp = {
                # using 587 port which is unencrypted I know but did not manage to make it working with 465
                # however this is very not probable that someone will sniff the network
                address = "smtp://smtp.free.fr:587";
                timeout = "60s";
                username = "eymeric.monitoring";
                sender = "Authelia <authelia@onyx.ovh>";
                subject = "[Authelia] {title}";
                startup_check_address = "eymericdechelette@gmail.com";
                disable_require_tls = false;
                disable_starttls = false;
                disable_html_emails = false;
              };
            };

            access_control = {
              default_policy = "deny";
              networks = [
                {
                  name = "internal";
                  networks = [
                    "127.0.0.1/32"
                    "77.42.31.199" # Ip of cyclamen which host gatus
                  ];
                }
              ];
              rules = [
                # be careful with the order of the rules it is important
                # https://www.authelia.com/configuration/security/access-control/#rule-matching
                {
                  domain_regex = ".*\.${base_domain_name}";
                  policy = "bypass";
                  networks = [ "internal" ];
                }
                {
                  domain_regex = ".*\.${base_domain_name}";
                  policy = "two_factor";
                  subject = [
                    [ "group:admin" ]
                  ];
                }
              ]
              ++ mkUserRule {
                appName = "homepage";
                two_factor = false;
              }
              ++ mkUserRule {
                appName = "librespeed";
              }
              ++ mkUserRule {
                appName = "nodered";
                groups = [ "home" ];
              }
              ++ mkUserRule {
                appName = "zigbee2mqtt";
                groups = [ "home" ];
              }
              ++ mkUserRule {
                appName = "esp_home";
                groups = [ "home" ];
              }
              ++ mkUserRule {
                appName = "apolline";
                two_factor = false;
              };
            };

            authentication_backend = {
              password_reset.disable = true;
              password_change.disable = true;
              file = {
                # a agenix managed yaml doc : https://www.authelia.com/reference/guides/passwords/#yaml-format
                path = config.age.secrets."authelia/authBackend".path;
                # letting password hashing settings to the default (argon2id)
              };
            };

            session = {
              cookies = [
                {
                  domain = base_domain_name;
                  authelia_url = "https://${config.authelia.domain}";
                  default_redirection_url = "https://${base_domain_name}";
                }
              ];
            };

            identity_providers.oidc = {
              authorization_policies = {
                home = {
                  default_policy = "deny";
                  rules = [
                    {
                      policy = "two_factor";
                      subject = "group:home";
                    }
                    {
                      policy = "two_factor";
                      subject = "group:admin";
                    }
                  ];
                };
                admin_only = {
                  default_policy = "deny";
                  rules = [
                    {
                      policy = "two_factor";
                      subject = "group:admin";
                    }
                  ];
                };
              };
              clients =
                [ ]
                ++ optionals config.nextcloud.enable [
                  {
                    client_name = "NextCloud";
                    client_id = "nextcloud";
                    client_secret = "{{ secret \"${config.age.derived."authelia/oidc-nextcloud-hash".path}\" }}";
                    public = false;
                    authorization_policy = "two_factor";
                    require_pkce = true;
                    pkce_challenge_method = "S256";
                    redirect_uris = [ "https://${config.nextcloud.domain}/apps/oidc_login/oidc" ];
                    scopes = [
                      "openid"
                      "profile"
                      "email"
                      "groups"
                    ];
                    userinfo_signed_response_alg = "none";
                    token_endpoint_auth_method = "client_secret_basic";
                  }
                ]
                ++ optionals config.forgejo.enable [
                  {
                    client_name = "ForgeJo";
                    client_id = "forgejo";
                    client_secret = "{{ secret \"${config.age.derived."authelia/oidc-forgejo-hash".path}\" }}";
                    public = false;
                    authorization_policy = "two_factor";
                    redirect_uris = [ "https://${config.forgejo.domain}/user/oauth2/authelia/callback" ];
                    scopes = [
                      "openid"
                      "email"
                      "profile"
                    ];
                    userinfo_signed_response_alg = "none";
                    token_endpoint_auth_method = "client_secret_basic";
                  }
                ]
                ++ optionals config.matrix.mas.enable [
                  {
                    client_name = "Matrix";
                    client_id = "K4XV9roQMaYIgP8X5dE1iSTEWQlIPSQG64m9OCIdzQgWkEMtYyoOsABGVbMPji-bcuEiBTUI";
                    client_secret = "{{ secret \"${config.age.derived."authelia/oidc-mas-hash".path}\" }}";
                    public = false;
                    authorization_policy = "two_factor";
                    redirect_uris = [
                      "https://${config.matrix.mas.domain}/upstream/callback/01H8PKNWKKRPCBW4YGH1RWV279"
                    ];
                    scopes = [
                      "openid"
                      "groups"
                      "profile"
                      "email"
                      "offline_access"
                    ];
                    grant_types = [
                      "refresh_token"
                      "authorization_code"
                    ];
                    response_types = [ "code" ];
                  }
                ]
                ++ optionals config.incus.enable [
                  {
                    client_id = "incus";
                    client_name = "Incus";
                    public = true;
                    authorization_policy = "two_factor";
                    redirect_uris = [
                      "https://${config.incus.domain}/oidc/callback"
                      "https://${config.incus.domain}/oidc/callback"
                    ];
                    audience = [
                      "https://${config.incus.domain}"
                    ];
                    scopes = [
                      "openid"
                      "offline_access"
                    ];
                    grant_types = [
                      "refresh_token"
                      "authorization_code"
                      "urn:ietf:params:oauth:grant-type:device_code"
                    ];
                    access_token_signed_response_alg = "RS256";
                    userinfo_signed_response_alg = "none";
                    token_endpoint_auth_method = "none";
                  }
                ]
                ++ [
                  {
                    client_id = "beszel";
                    client_name = "Beszel";
                    client_secret = "$pbkdf2-sha512$310000$a5eI50mjNqSpsIt4zWbXPw$W9.fVZBp6QqyhVJMCQbRFbSuGGzHZf/.kWP0NcjtVORXGOs4BPbWPfW7x/kYyW8dk/Pj9kzb9j4sOZ6KV.9pZQ";
                    public = false;
                    authorization_policy = "two_factor";
                    require_pkce = true;
                    pkce_challenge_method = "S256";
                    redirect_uris = [
                      "https://${config.beszel.hub.domain}/api/oauth2-redirect"
                    ];
                    scopes = [
                      "openid"
                      "email"
                      "profile"
                    ];
                    response_types = [
                      "code"
                    ];
                    grant_types = [
                      "authorization_code"
                    ];
                    access_token_signed_response_alg = "none";
                    userinfo_signed_response_alg = "none";
                    token_endpoint_auth_method = "client_secret_basic";
                  }
                ]
                ++ [
                  {
                    client_id = "headscale";
                    client_name = "Headscale";
                    client_secret = "{{ secret \"${config.age.derived."authelia/oidc-headscale-hash".path}\" }}";
                    public = false;
                    authorization_policy = "two_factor";
                    require_pkce = true;
                    pkce_challenge_method = "S256";
                    redirect_uris = [
                      "https://${config.headscale.domain}/oidc/callback"
                    ];
                    scopes = [
                      "openid"
                      "email"
                      "profile"
                      "groups"
                    ];
                    response_types = [
                      "code"
                    ];
                    grant_types = [
                      "authorization_code"
                    ];
                    access_token_signed_response_alg = "none";
                    userinfo_signed_response_alg = "none";
                    token_endpoint_auth_method = "client_secret_basic";
                  }
                  {
                    client_id = "headplane";
                    client_name = "Headplane";
                    client_secret = "{{ secret \"${config.age.derived."authelia/oidc-headplane-hash".path}\" }}";
                    public = false;
                    authorization_policy = "admin_only";
                    require_pkce = true;
                    pkce_challenge_method = "S256";
                    redirect_uris = [
                      "https://${config.headplane.domain}/admin/oidc/callback"
                    ];
                    scopes = [
                      "openid"
                      "email"
                      "profile"
                      "groups"
                    ];
                    response_types = [
                      "code"
                    ];
                    grant_types = [
                      "authorization_code"
                    ];
                    access_token_signed_response_alg = "none";
                    userinfo_signed_response_alg = "none";
                    token_endpoint_auth_method = "client_secret_basic";
                  }
                ]
                ++ optionals config.home_assistant.enable [
                  {
                    client_id = "homeassistant";
                    client_name = "Home Assistant";
                    client_secret = "$pbkdf2-sha512$310000$uasQPh3/FzsdDPmOS1ys2A$bIbNmhzrLh8N3Kfrja5MNw7asN.tVUulp2A1s9FDCsrNtIRnMydQnqPelaxrxtDD1IHv.rJqZUJsOFJWTQOp7g";
                    public = false;
                    require_pkce = true;
                    pkce_challenge_method = "S256";
                    authorization_policy = "home";
                    redirect_uris = [
                      "https://${config.home_assistant.domain}/auth/oidc/callback"
                    ];
                    scopes = [
                      "openid"
                      "profile"
                      "groups"
                    ];
                    access_token_signed_response_alg = "RS256";
                    token_endpoint_auth_method = "client_secret_post";
                  }
                ]
                ++
                  optionals true
                    # config.services.lasuite-meet.enable
                    [
                      {
                        client_id = "lasuite-meet";
                        client_name = "La Suite Meet";
                        client_secret = "{{ secret \"${config.age.derived."authelia/oidc-lasuite-meet-hash".path}\" }}";
                        public = false;
                        authorization_policy = "two_factor";
                        consent_mode = "explicit";
                        redirect_uris = [
                          "https://${config.lasuite-meet.domain}/api/v1.0/callback/"
                        ];
                        scopes = [
                          "openid"
                          "email"
                          "profile"
                        ];
                        userinfo_signed_response_alg = "none";
                        token_endpoint_auth_method = "client_secret_post";
                      }
                    ];
            };
          };
        };
      };

      postgresql = {
        enable = true;
        ensureDatabases = [ "authelia" ];
        ensureUsers = [
          {
            name = "authelia";
            ensureDBOwnership = true;
          }
        ];
      };
    };
  };
}
