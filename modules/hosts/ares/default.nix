{ inputs, self, ... }:
{
  flake.nixosConfigurations.ares = inputs.nixpkgs.lib.nixosSystem {
    modules = [
      self.nixosModules.hostAres
    ];
  };

  flake.nixosModules.hostAres =
    { pkgs, ... }:
    {
      imports = [
        inputs.home-manager.nixosModules.default
        inputs.nixos-hardware.nixosModules.omen-16-n0280nd

        self.nixosModules.common-bundle
        self.nixosModules.user

        self.nixosModules.hyprland
        self.nixosModules.gnome
        # self.nixosModules.niri
        self.nixosModules.cloudflare-warp
        self.nixosModules.bluetooth
        self.nixosModules.btrfs
        self.nixosModules.nvidia
        self.nixosModules.sleep

        self.nixosModules.plymouth
        self.nixosModules.stylix

        self.nixosModules.avahi
        self.nixosModules.docker
        # self.nixosModules.keyd
        self.nixosModules.tailscale
        self.nixosModules.printing

        self.nixosModules.wine

        self.nixosModules.automatic-timezone
        self.nixosModules.battery
        self.nixosModules.secure-boot
        self.nixosModules.zswap
      ];

      preferences = {
        user = {
          name = "mathai";
          extraGroups = [
            "networkmanager"
            "wheel"
            "dialout"
            "i2c" # ddcutil: external monitor brightness
          ];
          sshKeys = [
            # Nothing phone
            "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDZuKdhHO+yxp5chNs7gEi2JaHCfqcv/ydVkxsT+JdTE nothing"
          ];
        };
        secure-boot.wait-for-network = false;
      };

      boot.kernelPackages = pkgs.linuxPackages_latest;

      home-manager = {
        users.mathai = self.homeModules.mathai-ares;
        useUserPackages = true;
        useGlobalPkgs = true;
      };

      # Keyboard (VIA/config tool) hidraw access
      services.udev.extraRules = ''
        KERNEL=="hidraw*", ATTRS{idVendor}=="258a", ATTRS{idProduct}=="010c", MODE="0660", GROUP="users"
        KERNEL=="hidraw*", ATTRS{idVendor}=="0603", ATTRS{idProduct}=="1020", MODE="0660", GROUP="users"
        SUBSYSTEM=="usb", ATTR{idVendor}=="258a", ATTR{idProduct}=="010c", MODE="0660", GROUP="users"
        SUBSYSTEM=="usb", ATTR{idVendor}=="0603", ATTR{idProduct}=="1020", MODE="0660", GROUP="users"
      '';

      networking.hostName = "ares";
      # Lets NetworkManager run the campus VPN (the profile itself was imported with nmcli).
      networking.networkmanager.plugins = [ pkgs.networkmanager-openvpn ];
      system.stateVersion = "24.05";
    };
}
