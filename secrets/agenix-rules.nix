let
  keys = rec {
    tulipe = [ "age1aq7l5msnq4leddht4sr3sm56v9qu408r94txwyutvz690tlxmdjss9lm94" ];
    cyclamen = [ "age1uvmenjw9k5y6qtvlu2clxfxe6ma9a4ecwl2gv36tlc2n99jaq4cq6e5fnt" ];
    jonquille = [ "age1ags68rkarp5ewj8dqzq74l48v8q7zdzesed3vp498e352grl3dzsqq3mww" ];
    lilas = [ "age1xphfpwj7v5wwvnuhhqyvwlp7susnmmnx2ttccmn630wd9q8y0a2swy8ekj" ];
    lotus = [ "age1lcw62jx877aqxcwlu855q2x6sq35khqart0we3j6qy8595dmsp6s8xyxnc" ];
    server = jonquille ++ cyclamen ++ lilas;
    desktop = tulipe;
    all = desktop ++ server ++ lotus;
  };

  secrets =
    defineSecrets "" [
      "githubToken"
      "smtpPasswordEnv"
      "smtpPassword"
    ]
    // defineSecrets "desktop" [
      "wifi"
    ]
    // defineSecrets "server" [
      "cockpit_private_key"
      "restic_key"

      # dynDNS
      "dyndns"
    ]
    // defineSecrets "tulipe" [
      "userPassword"
      "rootPassword"
      "polyjam_wifi_password"
    ]
    // defineSecrets "lilas" [
      "rootPassword"
      "kvmd"
    ]
    // defineSecrets "lotus" [
      "rootPassword"
    ]
    // defineSecrets "jonquille" [
      "rootPassword"

      # Nextcloud
      "nextcloudSecretFile"
      "nextcloudDspPassword"
      "onlyofficeDocumentServerKey"
      "onlyofficeNonce"

      # Homepage
      "homepage"

      # Matrix
      "matrix_shared_secret"
      "matrix_sliding_sync"
      "matrix_signing_key"
      "mas_matrix_secret"
      "mas_authelia_secret"
      "mas_encryption"
      "mas_ERoVDasMln"
      "mas_Say3DRq9iv"
      "mas_g38dzwm5Ug"
      "mas_vIIeN3Ao1A"
      "livekit_api_key"
      "mautrix_instagram_encryption"
      "telegram_credentials"

      # cache
      "cache-priv-key.pem"

      # Authelia
      "authelia/storageKey"
      "authelia/jwtKey"
      "authelia/authBackend"
      "authelia/oAuth2PrivateKey"
      "authelia/gitlabSecret"
      "authelia/oAuth2HmacSecret"
      "authelia/forgejoKey"

      "apolline"
      "node_red"

      # forgejo
      "forgejo_runner_token"

      # ntfy
      "ntfy_auth_users_env"

      # Zigbee2MQTT
      "zigbee2mqtt/zigbee2mqtt"
      "zigbee2mqtt/homeassistant"
      "zigbee2mqtt/env"
    ]
    // defineSecrets "cyclamen" [
      "rootPassword"
      "headscale_oidc"
      "kvmdHttpHeader"
      "gatusEnv"
      "headplane_cookie"
      "headscale_api_key"
      "headplane_oidc"
      "headplane_pre_authkey"

      # La Suite Meet
      "lasuite-meet"
      "livekit-keyFile"
    ];

  defineSecrets =
    name: secrets:
    builtins.listToAttrs (
      map (secret: {
        name = "${if name != "" then "${name}/" else ""}${secret}.age";
        value = {
          publicKeys = keys.${if name != "" then name else "all"};
          armor = true;
        };
      }) secrets
    );
in
secrets
