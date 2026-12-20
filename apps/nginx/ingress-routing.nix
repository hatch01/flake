{
  config,
  lib,
  ...
}:
let
  inherit (lib)
    mkIf
    mkEnableOption
    mkOption
    types
    ;
  nodes = config.nginx.ingressRouting.k3sNodes;
  nichihachi = "~^(nichihachi\\.net|.*\\.nichihachi\\.net)$";
  localNames = lib.concatLists (
    lib.mapAttrsToList (
      name: host:
      if name == nichihachi || name == "_" then
        [ ]
      else
        [ (if host.serverName == null then name else host.serverName) ] ++ host.serverAliases
    ) config.services.nginx.virtualHosts
  );
  localPattern = lib.concatMapStringsSep "|" lib.escapeRegex localNames;
in
{
  options = {
    nginx.ingressRouting = {
      enable = mkEnableOption "HTTP and TLS ingress routing";
      k3sNodes = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "K3s ingress addresses for unmatched HTTP hosts and TLS names.";
      };
      nichihachiIp = mkOption {
        type = types.str;
        description = "IP address to redirect nichihachi.net traffic to";
      };
    };
  };

  config = mkIf config.nginx.ingressRouting.enable {
    # plain HTTP redirect
    services.nginx.virtualHosts.${nichihachi} = {
      locations."/" = {
        return = "301 https://$host$request_uri";
      };
    };

    nginx.ports.httpsRedirect = 4444;
    services.tlsrouter = {
      enable = true;
      # Listen where the front-end (sslh) expects TLS, or on :443 if none.
      listen = ":${toString config.nginx.ports.https}";
      routes = {
        "/(?i)(^|\\.)nichihachi\\.net\\.?$/" = {
          backend = "${config.nginx.ingressRouting.nichihachiIp}:443";
        };
        # tlsrouter sorts routes by key. Both explicit patterns precede /.*/.
        "${if nodes == [ ] then "/.*/" else "/(?i)^(${localPattern})\\.?$/"}" = {
          backend = "127.0.0.1:${toString config.nginx.ports.httpsRedirect}";
          proxy = true;
        };
      }
      // lib.optionalAttrs (nodes != [ ]) {
        "/.*/".backend = "127.0.0.1:4445";
      };
    };

    services.nginx.upstreams.k3s.extraConfig = mkIf (nodes != [ ]) "zone k3s_http 64k;";
    services.nginx.upstreams.k3s.servers = mkIf (nodes != [ ]) (
      lib.genAttrs (map (ip: "${ip}:80") nodes) (_: { })
    );
    services.nginx.virtualHosts."_" = mkIf (nodes != [ ]) {
      default = true;
      listen = builtins.filter (socket: !socket.ssl) config.services.nginx.defaultListen;
      locations."/" = {
        proxyPass = "http://k3s";
        proxyWebsockets = true;
        extraConfig = "proxy_connect_timeout 3s;";
      };
    };

    # Keep TLS intact so the ingress chooses the certificate.
    services.nginx.streamConfig = mkIf (nodes != [ ]) ''
      upstream k3s_tls {
        zone k3s_tls 64k;
        ${lib.concatMapStringsSep "\n" (ip: "server ${ip}:443;") nodes}
      }
      server {
        listen 127.0.0.1:4445;
        proxy_connect_timeout 3s;
        proxy_pass k3s_tls;
      }
    '';
  };
}
