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

  # Linux netns do not inherit sysctl from the host; enable IPv6 forwarding inside ns-onyx
  # and disable accept-dns so cyclamen doesn't loop on itself when serving exit-node DNS
  # (hydrascale runs `tailscale up --accept-dns=true` on every start).
  systemd.services.hydrascale.postStart = ''
    for _ in $(seq 1 30); do
      if ${lib.getExe pkgs.hydrascale} exec onyx -- ${lib.getExe' pkgs.procps "sysctl"} -w net.ipv6.conf.all.forwarding=1 >/dev/null 2>&1 \
        && ${lib.getExe pkgs.hydrascale} exec onyx -- ${lib.getExe pkgs.tailscale} --socket=/var/lib/hydrascale/state/onyx/tailscaled.sock status >/dev/null 2>&1; then
        sleep 5
        ${lib.getExe pkgs.hydrascale} exec onyx -- ${lib.getExe pkgs.tailscale} --socket=/var/lib/hydrascale/state/onyx/tailscaled.sock set --accept-dns=false --advertise-exit-node >/dev/null 2>&1
        break
      fi
      sleep 1
    done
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
