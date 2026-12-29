{
  # Compresses swapped-out memory in RAM first, so less of it reaches the swapfile on the SSD.
  # Unlike zram it sits in front of that swapfile, which hibernation needs anyway.
  flake.nixosModules.zswap = {
    boot.zswap.enable = true;
  };
}
