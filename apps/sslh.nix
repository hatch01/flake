{
  lib,
  config,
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
    sslh = {
      enable = mkEnableOption "enable sslh";
      port = mkOption {
        type = types.int;
        default = 443;
        description = "The port on which sslh will listen";
      };
    };
  };

  config = mkIf config.sslh.enable {
    nginx.ports.https = mkIf config.nginx.enable 4443;
    services.sslh = {
      enable = true;
      listenAddresses = [
        "0.0.0.0"
        "[::]"
      ];
      port = config.sslh.port;
      method = "ev";
      settings = {
        timeout = 1000;
        transparent = true;
        protocols = [
          {
            name = "ssh";
            host = "localhost";
            port = "22";
          }
          {
            name = "tls";
            host = "localhost";
            port = toString config.nginx.ports.https;
          }
        ];
      };
    };

    # sslh transparent mode drops 127.0.0.0/8 packets leaving non-lo interfaces
    # in mangle POSTROUTING (priority -150). That runs before netavark's srcnat
    # POSTROUTING (priority +100) can masquerade localhost-bound podman port
    # mappings (marked 0x2000), causing connections to 127.0.0.1:<port> to time out.
    systemd.services.sslh = mkIf config.virtualisation.podman.enable {
      preStart = lib.mkAfter ''
        while iptables -w -t mangle -D POSTROUTING -o podman+ -s 127.0.0.0/8 -m connmark --mark 0x2000/0x2000 -j ACCEPT 2>/dev/null; do :; done
        iptables -w -t mangle -I POSTROUTING 1 -o podman+ -s 127.0.0.0/8 -m connmark --mark 0x2000/0x2000 -j ACCEPT
      '';
      postStop = lib.mkAfter ''
        while iptables -w -t mangle -D POSTROUTING -o podman+ -s 127.0.0.0/8 -m connmark --mark 0x2000/0x2000 -j ACCEPT 2>/dev/null; do :; done
      '';
    };
  };
}
