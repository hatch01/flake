{
  config,
  lib,
  mkSecret,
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

  harmoniaConfig = {
    enable = true;
    signKeyPaths = [ config.age.secrets."cache-priv-key.pem".path ];
    settings = {
      bind = "[::]:${toString config.nixCache.port}";
    };
  };
in
{
  options = {
    nixCache = {
      enable = mkEnableOption "enable nixCache";
      domain = mkOption {
        type = types.str;
        default = "cache.${base_domain_name}";
        description = "The domain of the nixCache instance";
      };
      port = mkOption {
        type = types.int;
        default = 5001;
      };
    };
  };

  config = mkIf config.nixCache.enable {
    age = {
      secrets = mkSecret "cache-priv-key.pem" { };
      generators."cache-priv-key.pem" = {
        type = "script";
        packages = [ "nix" ];
        stateful = true;
        description = "Harmonia Nix binary cache signing private key";
        script = ''
          tmpdir=$(mktemp -d)
          trap 'rm -rf "$tmpdir"' EXIT
          nix-store --generate-binary-cache-key "${config.nixCache.domain}-1" "$tmpdir/priv.pem" "$tmpdir/pub.pem"
          cp "$tmpdir/priv.pem" "$OUT_FILE"
        '';
      };
    };
    systemd.services.harmonia.restartTriggers = [
      config.age.secrets."cache-priv-key.pem".file
    ];
    services.harmonia.cache = harmoniaConfig;
  };
}
