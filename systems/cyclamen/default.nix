{
  base_domain_name,
  lib,
  pkgs,
  ...
}:

{
  imports = [ ];

  headscale.enable = true;
  headplane.enable = true;
  hydrascale.enable = true;
  hydrascale.onyxSkipDNSRefresh = true;
  hydrascale.extraTailnets = [
    {
      id = "tailscale_alex";
      host_access = true;
    }
  ];

  # Enable IPv6 forwarding & loose reverse path filtering for Tailscale exit node
  # (hydrascale's NixOS module already sets net.ipv4.ip_forward = 1)
  boot.kernel.sysctl."net.ipv6.conf.all.forwarding" = lib.mkDefault 1;
  networking.firewall.checkReversePath = lib.mkDefault "loose";

  # Enable IPv6 forwarding in ns-onyx and keep Tailscale from sending exit-node DNS
  # back to cyclamen. The DNS refresh is disabled above so it can't undo this.
  systemd.services.hydrascale.postStart = ''
    onyx() {
      ${lib.getExe' pkgs.coreutils "timeout"} 5s ${lib.getExe pkgs.hydrascale} exec onyx -- "$@"
    }

    for _ in $(seq 1 30); do
      if onyx ${lib.getExe' pkgs.procps "sysctl"} -w net.ipv6.conf.all.forwarding=1 \
        && onyx ${lib.getExe pkgs.tailscale} --socket=/var/lib/hydrascale/state/onyx/tailscaled.sock set --accept-dns=false --advertise-exit-node; then
        echo "onyx: exit node enabled with Tailscale DNS disabled"
        exit 0
      fi
      sleep 1
    done
    echo "onyx: exit node configuration did not apply" >&2
  '';

  beszel.hub.enable = true;
  nginx.enable = true;
  nginx.acme.enable = true;
  gatus.enable = true;
  ddclient.enable = true;
  ddclient.domains = [ "vps.${base_domain_name}" ];
  fail2ban.enable = true;
  lasuite-meet.enable = true;
  adguard.enable = true;

  cockpit.enable = true;
  cockpit.domain = "cyclamen:9090";

  boot.loader.grub.enable = true;
  container.enable = lib.mkForce false;

  age.identityPaths = [ "/etc/age/key" ];

}
