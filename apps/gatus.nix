{
  config,
  lib,
  pkgs,
  base_domain_name,
  mkSecrets,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkOption
    mkIf
    types
    ;

  interval = "30s";
  alerts = [
    { type = "email"; }
    {
      type = "discord";
      send-on-resolved = true;
    }
  ];
  default_group = "onyx";
  default_conditions = [
    "[STATUS] == 200"
    "[RESPONSE_TIME] < 10000"
  ];

  mkGatusCheck =
    {
      name,
      url,
      conditions ? [ ],
      group ? default_group,
    }:
    {
      inherit interval alerts group;
      name = name;
      url = url;
      conditions = default_conditions ++ conditions;
    };
in
{
  options = {
    gatus = {
      enable = mkEnableOption "enable gatus";
      domain = mkOption {
        type = types.str;
        default = "gatus.${base_domain_name}";
        description = "The domain of the gatus instance";
      };
      port = mkOption {
        type = types.int;
        default = 8087;
        description = "The port to listen on";
      };
    };
  };

  imports = [ ./postgres.nix ];

  config = mkIf config.gatus.enable {
    age.secrets = mkSecrets {
      "kvmdHttpHeader" = { };
      "gatusEnv" = { };
    };
    systemd.services.gatus = {
      restartTriggers = [
        config.age.secrets.kvmdHttpHeader.file
        config.age.secrets.gatusEnv.file
        config.age.secrets."smtpPasswordEnv".file
      ];
      serviceConfig.EnvironmentFile = [
        config.age.secrets.kvmdHttpHeader.path
        config.age.secrets.gatusEnv.path
      ];
    };

    services.postgresql.enable = true;
    services.gatus = {
      enable = true;
      environmentFile = config.age.secrets."smtpPasswordEnv".path;

      configFile = pkgs.callPackage (
        {
          runCommand,
          remarshal,
        }:
        runCommand "gatus.yaml"
          {
            nativeBuildInputs = [ remarshal ];
            value = builtins.toJSON {
              web.port = config.gatus.port;
              storage = {
                type = "postgres";
                path = "postgresql:///gatus?host=/run/postgresql";
              };
              endpoints = [
                (mkGatusCheck {
                  name = "authelia";
                  url = "https://${config.authelia.domain}/api/health";
                  conditions = [ "[BODY].status == OK" ];
                })
                (mkGatusCheck {
                  name = "cockpit";
                  url = "https://cockpit.${base_domain_name}/ping";
                })
                (mkGatusCheck {
                  name = "nextcloud";
                  url = "https://${config.nextcloud.domain}/status.php";
                  conditions = [
                    "[BODY].installed == true"
                    "[BODY].maintenance == false"
                    "[BODY].needsDbUpgrade == false"
                  ];
                })
                (mkGatusCheck {
                  name = "forge";
                  url = "https://${config.forgejo.domain}/api/healthz";
                  conditions = [ "[BODY].status == pass" ];
                })
                (mkGatusCheck {
                  name = "homepage";
                  url = "https://${config.homepage.domain}";
                })

                (mkGatusCheck {
                  name = "speedtest";
                  url = "https://${config.librespeed.domain}/backend/empty.php";
                })
                (mkGatusCheck {
                  name = "matrix synapse health";
                  url = "https://${config.matrix.domain}/health";
                  conditions = [
                    "[BODY] == OK"
                  ];
                })
                (mkGatusCheck {
                  name = "home_assistant";
                  url = "https://${config.home_assistant.domain}/manifest.json";
                })
                (mkGatusCheck {
                  name = "zigbee2mqtt";
                  url = "https://${config.zigbee2mqtt.domain}/";
                })
                (mkGatusCheck {
                  name = "nodered";
                  url = "https://${config.nodered.domain}/health";
                })
                # DoH GET for one.one.one.one IN A (base64url DNS wire format).
                # Match RDLENGTH's low byte (4) and the four bytes of 1.1.1.1.
                (
                  let
                    ipv4Answer = builtins.fromJSON ''"\u0004\u0001\u0001\u0001\u0001"'';
                  in
                  (mkGatusCheck {
                    name = "adguard";
                    url = "https://${config.adguard.domain}/dns-query?dns=AAABAAABAAAAAAAAA29uZQNvbmUDb25lA29uZQAAAQAB";
                    conditions = [ "[BODY] == pat(*${ipv4Answer}*)" ];
                  })
                  // {
                    headers.Accept = "application/dns-message";
                    client.ignore-redirect = true;
                  }
                )
                (mkGatusCheck {
                  name = "lmatrix lk-jwt-service";
                  url = "https://${config.matrix.domain}/livekit/jwt/healthz";
                })
                (mkGatusCheck {
                  name = "matrix authentication service";
                  url = "https://${config.matrix.mas.domain}/health";
                  conditions = [
                    "[BODY] == ok"
                  ];
                })
                (mkGatusCheck {
                  name = "ntfy";
                  url = "https://${config.ntfy.domain}";
                })
              ]
              ++ lib.optionals config.music-assistant.enable [
                (mkGatusCheck {
                  name = "music-assistant";
                  url = "https://${config.music-assistant.domain}";
                })
              ]
              ++ [
                {
                  inherit interval alerts;
                  group = default_group;
                  name = "pikvm";
                  url = "https://lilas/api/info";
                  client.insecure = true;
                  headers = {
                    "Authorization" = "\${KVMD_HTTP_HEADER}";
                  };
                  conditions = default_conditions ++ [
                    "[BODY].ok == true"
                  ];
                }

                (mkGatusCheck {
                  name = "la suite meet";
                  url = "https://${config.lasuite-meet.domain}/";
                  conditions = [
                    "[STATUS] == 200"
                  ];
                })

                # polypresence
                (mkGatusCheck {
                  name = "polypresence back";
                  url = "https://polypresence.fr/api/status";
                  conditions = [
                    "[BODY].status == ok"
                  ];
                  group = "polypresence";
                })
                (mkGatusCheck {
                  name = "polypresence front";
                  url = "https://polypresence.fr/";
                  group = "polypresence";
                })

                # pimprenelles
                (mkGatusCheck {
                  name = "pimprenelles";
                  url = "https://www.pimprenelles.bio";
                  group = "pimprenelles";
                })
                (mkGatusCheck {
                  name = "robolyon";
                  url = "https://nas.robolyon.com";
                })

              ]
              ++ [
                # nichihachi
                (mkGatusCheck {
                  name = "Immich Nichi Hachi";
                  url = "https://immich.nichihachi.net";
                  group = "nichihachi";
                })
                (mkGatusCheck {
                  name = "Nextcloud Nichi Hachi";
                  url = "https://nextcloud.nichihachi.net/status.php";
                  conditions = [
                    "[BODY].installed == true"
                    "[BODY].maintenance == false"
                    "[BODY].needsDbUpgrade == false"
                  ];
                  group = "nichihachi";
                })
                (mkGatusCheck {
                  name = "VaultWarden Nichi Hachi";
                  url = "https://vw.nichihachi.net";
                  group = "nichihachi";
                })
                (mkGatusCheck {
                  name = "Grafana Nichi Hachi";
                  url = "https://grafana.nichihachi.net/api/health";
                  conditions = [
                    "[BODY].database == ok"
                    "[STATUS] == 200"
                  ];
                  group = "nichihachi";
                })
                (mkGatusCheck {
                  name = "Matrix Synapse Nichi Hachi";
                  url = "https://nichihachi.net/health";
                  conditions = [
                    "[BODY] == OK"
                  ];
                  group = "nichihachi";
                })
                (mkGatusCheck {
                  name = "Dockge Nichi Hachi";
                  url = "https://dockge.nichihachi.net";
                  group = "nichihachi";
                })
                (mkGatusCheck {
                  name = "Forgejo Nichi Hachi";
                  url = "https://git.nichihachi.net";
                  group = "nichihachi";
                })
                (mkGatusCheck {
                  name = "Languagetool Nichi Hachi";
                  url = "https://languagetool.nichihachi.net/v2/languages";
                  group = "nichihachi";
                })
                (mkGatusCheck {
                  name = "Wakapi Nichi Hachi";
                  url = "https://wakapi.nichihachi.net";
                  group = "nichihachi";
                })
                (mkGatusCheck {
                  name = "NTFY Nichi Hachi";
                  url = "https://ntfy.nichihachi.net";
                  group = "nichihachi";
                })
              ]
              ++ [
                # Claq
                (mkGatusCheck {
                  name = "Claq authelia";
                  url = "https://auth.ponton-mathi.eu/api/health";
                  conditions = [ "[BODY].status == OK" ];
                  group = "claq";
                })
                (mkGatusCheck {
                  name = "Claq immich";
                  url = "https://immich.ponton-mathi.eu/api/server/ping";
                  conditions = [ "[BODY].res == pong" ];
                  group = "claq";
                })
              ]
              ++ [
                # Alex
                (mkGatusCheck {
                  name = "Alex vaultwarden";
                  url = "https://vault.kongoseki.fr";
                  group = "alex";
                })
                (mkGatusCheck {
                  name = "Alex nextcloud";
                  url = "https://cloud.kongoseki.fr/status.php";
                  conditions = [
                    "[BODY].installed == true"
                    "[BODY].maintenance == false"
                    "[BODY].needsDbUpgrade == false"
                  ];
                  group = "alex";
                })
                (mkGatusCheck {
                  name = "Alex immich";
                  url = "https://photos.kongoseki.fr/api/server/ping";
                  conditions = [ "[BODY].res == pong" ];
                  group = "alex";
                })
                (mkGatusCheck {
                  name = "Alex jellyfin";
                  url = "https://jellyfin.kongoseki.fr/health";
                  group = "alex";
                })
              ]
              ++ [
                # flashonfire
                {
                  inherit interval alerts;
                  name = "lithium.ovh";
                  url = "https://lithium.ovh";
                  group = "flashonfire";
                  conditions = [
                    "[RESPONSE_TIME] < 1000"
                    "[STATUS] == 401"
                  ];
                }
              ];
            };
            passAsFile = [ "value" ];
            preferLocalBuild = true;
          }
          ''
            remarshal --from json --to yaml-1.1 "$valuePath" "$out"
            echo "
            alerting:
              discord:
                webhook-url: \"\$WEBHOOK_URL\"
              email:
                client:
                  insecure: true
                default-alert:
                  send-on-resolved: true
                from: Gatus <gatus@free.fr>
                host: smtp.free.fr
                password: \"\$SMTP_PASSWORD\"
                port: 587
                to: eymeric.monitoring@free.fr
                username: eymeric.monitoring
                overrides:
                  - group: pimprenelles
                    to: snoel@outlook.fr
                  - group: nichihachi
                    to: nichi.hc@proton.me
                  - group: claq
                    to: mathieu.ponton+notifs@gmail.com
                  - group: alex
                    to: alex@kongoseki.fr
                  - group: flashonfire
                    to: flashonfire@proton.me" >> "$out"
          ''
      ) { };
    };

    postgres.initialScripts = [
      ''
        CREATE ROLE "gatus" LOGIN;
        CREATE DATABASE "gatus" WITH OWNER "gatus";
      ''
    ];
  };
}
