{
  lib,
  config,
  base_domain_name,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkOption
    mkIf
    types
    ;
in
{
  options = {
    lasuite-meet = {
      enable = mkEnableOption "Enable La Suite Meet";
      domain = mkOption {
        type = types.str;
        default = "meet.${base_domain_name}";
        description = "The domain of La Suite Meet";
      };
    };
  };

  config = mkIf config.lasuite-meet.enable {
    age.derived = {
      "lasuite-meet-livekit-secret" = {
        salt = "lasuite-meet-livekit";
        len = 48;
      };
      "livekit-keyFile" = {
        source = null;
        sources.lk = {
          derived = "lasuite-meet-livekit-secret";
        };
        format = "template";
        template = "lasuite-meet: @lk@\n";
      };
      "lasuite-meet" = {
        salt = "oidc-lasuite-meet";
        len = 64;
        sources.lk = {
          derived = "lasuite-meet-livekit-secret";
        };
        format = "template";
        template = ''
          OIDC_RP_CLIENT_SECRET=@SECRET@
          LIVEKIT_API_KEY=lasuite-meet
          LIVEKIT_API_SECRET=@lk@
        '';
      };
    };

    systemd.services.lasuite-meet.restartTriggers = [
      config.age.derived.lasuite-meet.restartTrigger
      config.age.derived.livekit-keyFile.restartTrigger
    ];

    services.lasuite-meet = {
      enable = true;
      inherit (config.lasuite-meet) domain;
      environmentFile = config.age.derived.lasuite-meet.path;

      enableNginx = true;
      postgresql.createLocally = true;
      redis.createLocally = true;

      # We disable the local LiveKit instance since we'll reuse the existing one
      # livekit.enable = false;
      livekit.keyFile = config.age.derived.livekit-keyFile.path;

      settings = {
        OIDC_OP_JWKS_ENDPOINT = "https://${config.authelia.domain}/jwks.json";
        OIDC_OP_AUTHORIZATION_ENDPOINT = "https://${config.authelia.domain}/api/oidc/authorization";
        OIDC_OP_TOKEN_ENDPOINT = "https://${config.authelia.domain}/api/oidc/token";
        OIDC_OP_USER_ENDPOINT = "https://${config.authelia.domain}/api/oidc/userinfo";
        OIDC_RP_CLIENT_ID = "lasuite-meet";
        OIDC_RP_SIGN_ALGO = "RS256";
        OIDC_RP_SCOPES = "openid email profile";
        OIDC_USERINFO_FULLNAME_FIELDS = "name";
        OIDC_USERINFO_SHORTNAME_FIELD = "preferred_username";

        LOGIN_REDIRECT_URL = "https://${config.lasuite-meet.domain}";
        LOGIN_REDIRECT_URL_FAILURE = "https://${config.lasuite-meet.domain}";
        LOGOUT_REDIRECT_URL = "https://${config.lasuite-meet.domain}";

        # Reuse existing LiveKit server configured in Element Call
        # LIVEKIT_API_URL = "wss://${config.matrix.domain}/livekit/sfu";
        LIVEKIT_API_URL = "https://${config.lasuite-meet.domain}/livekit/";
      };
    };

    # Inject ACME / SSL settings for the Nginx virtual host configured by La Suite Meet
    services.nginx.virtualHosts."${config.lasuite-meet.domain}" = {
      forceSSL = config.nginx.acme.enable;
      enableACME = config.nginx.acme.enable;
    };
  };
}
