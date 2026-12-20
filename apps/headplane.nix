{
  lib,
  config,
  pkgs,
  base_domain_name,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkOption
    mkIf
    ;
in
{
  options = {
    headplane.enable = mkEnableOption "Enable Headplane";
    headplane.port = mkOption {
      type = lib.types.int;
      default = 8094;
      description = "The port of the Headplane UI";
    };
    headplane.domain = mkOption {
      type = lib.types.str;
      default = config.headscale.domain;
      description = "The domain of the Headplane UI";
    };
  };

  config = mkIf config.headplane.enable {
    age.derived = {
      "headplane_cookie" = {
        salt = "headplane-cookie";
        len = 32;
        owner = "headscale";
        group = "headscale";
      };
      "headplane_oidc" = {
        salt = "oidc-headplane";
        len = 64;
        owner = "headscale";
        group = "headscale";
      };
    };

    systemd.services.headplane-api-key = {
      description = "Generate or rotate Headscale API key for Headplane";
      after = [ "headscale.service" ];
      requires = [ "headscale.service" ];
      before = [ "headplane.service" ];
      wantedBy = [ "headplane.service" ];
      serviceConfig = {
        Type = "oneshot";
      };
      script = ''
        set -euo pipefail
        KEY_DIR="/var/lib/headplane"
        KEY_PATH="$KEY_DIR/headscale_api_key"
        mkdir -p "$KEY_DIR"
        chown ${config.services.headscale.user}:${config.services.headscale.group} "$KEY_DIR"
        chmod 0750 "$KEY_DIR"

        if [ ! -s "$KEY_PATH" ] || [ -z "$(find "$KEY_PATH" -mtime -60 2>/dev/null)" ]; then
          tmp="$(mktemp "$KEY_DIR/.headscale_api_key.XXXXXX")"
          trap 'rm -f "$tmp"' EXIT
          ${lib.getExe config.services.headscale.package} apikeys create -e 90d | tr -d '\n' > "$tmp"
          chown ${config.services.headscale.user}:${config.services.headscale.group} "$tmp"
          chmod 0400 "$tmp"
          mv "$tmp" "$KEY_PATH"
          if systemctl is-active --quiet headplane.service; then
            systemctl restart headplane.service
          fi
        fi
      '';
    };

    systemd.timers.headplane-api-key = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "weekly";
        Persistent = true;
      };
    };

    systemd.services.headplane = {
      after = [ "headplane-api-key.service" ];
      requires = [ "headplane-api-key.service" ];
      restartTriggers = [
        config.age.derived.headplane_cookie.restartTrigger
        config.age.derived.headplane_oidc.restartTrigger
      ];
    };

    services.headplane = {
      enable = true;
      settings = {
        server = {
          host = "127.0.0.1";
          port = config.headplane.port;
          base_url = "https://${config.headplane.domain}";
          cookie_secret_path = config.age.derived.headplane_cookie.path;
          cookie_secure = true;
        };

        headscale = {
          url = "http://127.0.0.1:${toString config.headscale.port}";
          public_url = "https://${config.headscale.domain}";
          config_path = "/etc/headscale/config.yaml";
          api_key_path = "/var/lib/headplane/headscale_api_key";
        };

        integration = {
          proc.enabled = true;
          agent = {
            enabled = true;
          };
        };

        oidc = {
          enabled = true;
          issuer = "https://${config.authelia.domain}";
          client_id = "headplane";
          client_secret_path = config.age.derived.headplane_oidc.path;
          scope = "openid profile email groups";
          use_pkce = true;
        };
      };
    };
  };
}
