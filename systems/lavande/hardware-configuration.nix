{ ... }:

{
  # Le matériel, le noyau, le device tree et l'initrd du Galaxy Note20 5G sont
  # fournis par Mobile NixOS (devices/samsung-c1s), pas par nixos-generate-config.

  zramSwap = {
    enable = true;
    memoryPercent = 100;
    algorithm = "lz4";
    priority = 100;
  };
  swapDevices = [
    {
      device = "/var/lib/c1s-swapfile";
      size = 4096;
      priority = 10;
    }
  ];
}
