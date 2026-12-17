{
  flake.nixosModules.secure-boot =
    {
      config,
      lib,
      ...
    }:
    {
      options.preferences.secure-boot.wait-for-network = lib.mkOption {
        type = lib.types.bool;
        default = false;
      };

      # Limine signs itself with the sbctl keys in /var/lib/sbctl.
      # Enabling secureBoot also forces enrollConfig, validateChecksums and
      # panicOnChecksumMismatch, and disables the boot menu editor.
      config = {
        boot = {
          initrd.systemd.network.wait-online.enable = config.preferences.secure-boot.wait-for-network;
          loader = {
            systemd-boot.enable = lib.mkForce false;
            efi.canTouchEfiVariables = true;
            limine = {
              enable = true;
              maxGenerations = 20; # Not enough space in /boot =(
              secureBoot.enable = true;
            };
          };
        };
      };
    };
}
