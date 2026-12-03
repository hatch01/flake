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
    mkIf
    mkOption
    types
    ;
in
{
  options = {
    incus = {
      enable = mkEnableOption "Enable incus";
      domain = mkOption {
        type = types.str;
        default = "incus.${base_domain_name}";
        description = "The domain name for the incus server";
      };
      port = mkOption {
        type = types.int;
        default = 8007;
        description = "The port for the incus server";
      };
    };
  };

  config = mkIf config.incus.enable {
    networking.nftables.enable = true;
    networking.firewall.trustedInterfaces = [
      "incusbr*"
      "tailscale0"
    ];
    virtualisation.vswitch.enable = true;
    services.ovn-central.enable = true;
    services.ovn-host.enable = true;

    services.resolved = {
      enable = true;
      settings.Resolve = {
        DNSOverTLS = false;
        DNSSEC = false;
      };
    };

    # Systemd service to configure resolved for incusbr0
    systemd.services.incus-dns-incusbr0 = {
      description = "Incus per-link DNS configuration for incusbr0";
      bindsTo = [ "sys-subsystem-net-devices-incusbr0.device" ];
      after = [ "sys-subsystem-net-devices-incusbr0.device" ];
      wantedBy = [ "sys-subsystem-net-devices-incusbr0.device" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = "yes";
      };
      script = ''
        # Get the DNS addresses from the bridge
        IPV4_ADDR=$(${config.virtualisation.incus.package}/bin/incus network get incusbr0 ipv4.address 2>/dev/null | cut -d'/' -f1 || echo "")
        IPV6_ADDR=$(${config.virtualisation.incus.package}/bin/incus network get incusbr0 ipv6.address 2>/dev/null | cut -d'/' -f1 || echo "")

        # Configure resolved with the DNS addresses
        if [ -n "$IPV4_ADDR" ]; then
          ${config.systemd.package}/bin/resolvectl dns incusbr0 "$IPV4_ADDR" || true
        fi
        if [ -n "$IPV6_ADDR" ]; then
          ${config.systemd.package}/bin/resolvectl dns incusbr0 "$IPV6_ADDR" || true
        fi

        # Configure DNS domain
        ${config.systemd.package}/bin/resolvectl domain incusbr0 '~incus' || true

        # Disable DNSSEC and DNS over TLS for the bridge
        ${config.systemd.package}/bin/resolvectl dnssec incusbr0 off || true
        ${config.systemd.package}/bin/resolvectl dnsovertls incusbr0 off || true
      '';
      preStop = ''
        ${config.systemd.package}/bin/resolvectl revert incusbr0 || true
      '';
    };

    systemd.services.incus-preseed.preStart = ''
      if ! ${config.virtualisation.incus.package}/bin/incus storage show default >/dev/null 2>&1; then
        mkdir -p /storage/incus
        ${config.virtualisation.incus.package}/bin/incus storage create default dir source=/storage/incus
      fi
    '';

    virtualisation.incus = {
      enable = true;
      package = pkgs.incus;
      ui.enable = true;
      preseed = {
        config = {
          "core.https_address" = "127.0.0.1:${toString config.incus.port}";
          "oidc.issuer" = "https://${config.authelia.domain}";
          "oidc.client.id" = "incus";
          "oidc.audience" = "https://${config.incus.domain}";
        };
        networks = [
          {
            name = "incusbr0";
            project = "default";
            config = {
              "ipv4.address" = "10.20.0.1/24";
              "ipv4.nat" = "true";
              "ipv6.address" = "fd42:1234:1234::1/64";
              "ipv6.nat" = "true";
              "ipv4.dhcp" = "true";
              "ipv4.dhcp.ranges" = "10.20.0.100-10.20.0.199";
              "ipv4.ovn.ranges" = "10.20.0.200-10.20.0.254";
              "ipv6.dhcp" = "true";
              "dns.mode" = "managed";
              "dns.domain" = "incus";
            };
          }
        ];
        storage_pools = [
          {
            # Omit `config.source` here: Incus rejects re-applying `source` on
            # subsequent `incus-preseed` runs ("Config key \"source\" is cluster member specific").
            name = "default";
            driver = "dir";
          }
        ];
        profiles = [
          {
            name = "default";
            project = "default";
            devices = {
              eth0 = {
                name = "eth0";
                network = "incusbr0";
                type = "nic";
              };
              root = {
                path = "/";
                pool = "default";
                type = "disk";
              };
            };
          }
        ];
      };
    };
  };
}
