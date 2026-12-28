{
  inputs,
  self,
  ...
}:
{
  flake.nixosConfigurations.hermes = inputs.nixpkgs.lib.nixosSystem {
    modules = [
      self.nixosModules.hostHermes
    ];
  };

  flake.nixosModules.hostHermes =
    { config, pkgs, ... }:
    {
      imports = [
        inputs.home-manager.nixosModules.default
        inputs.nixos-hardware.nixosModules.raspberry-pi-4

        self.diskoConfigurations.hermes

        self.nixosModules.server-bundle
        self.nixosModules.user

        self.nixosModules.sops

        self.nixosModules.avahi
        self.nixosModules.bazarr
        self.nixosModules.caddy
        self.nixosModules.calibre-web
        self.nixosModules.cloudflare-warp
        self.nixosModules.immich
        self.nixosModules.jellyfin
        self.nixosModules.jellyseerr
        self.nixosModules.glance
        self.nixosModules.prowlarr
        self.nixosModules.qbittorrent
        self.nixosModules.radarr
        self.nixosModules.sonarr
        self.nixosModules.tailscale
        self.nixosModules.vaultwarden
      ];

      preferences = {
        user = {
          name = "mathai";
          extraGroups = [
            "networkmanager"
            "wheel"
            "dialout"
          ];
          sshKeys = [
            # Ares public key
            "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBqAjPS8h1F+nNPJmU6nQErFPBU3GTbAhf36gXrVWePF mathai"
          ];
        };
      };

      environment.systemPackages = with pkgs; [
        raspberrypifw
        git
        neovim
      ];

      boot.kernelPackages = pkgs.linuxPackages;

      home-manager = {
        users.mathai = self.homeModules.mathai-hermes;
        useUserPackages = true;
        useGlobalPkgs = true;
      };

      # Rebuilds every night from the main branch on GitHub. Anything rebuilt here without being pushed is undone by
      # the next run.
      system.autoUpgrade = {
        enable = true;
        flake = "github:mathaimp/.dotfiles";
        upgrade = false; # only updates channels, which flakes don't use
        flags = [
          "-L" # print build logs
        ];
        dates = "05:00";
        randomizedDelaySec = "45min";
      };

      # The flake needs the private nix-secrets repo. Root gets its own copy of the read-only deploy key, because the
      # one in ~/.ssh only exists while the user is logged in. Port 443, as in the home ssh module.
      sops.secrets."private_keys/github" = { };
      systemd.services.nixos-upgrade.environment.GIT_SSH_COMMAND = toString [
        "ssh"
        "-i ${config.sops.secrets."private_keys/github".path}"
        "-o IdentitiesOnly=yes"
        "-o HostName=ssh.github.com"
        "-o Port=443"
        "-o HostKeyAlias=github.com"
      ];
      # From https://api.github.com/meta
      programs.ssh.knownHosts."github.com".publicKey =
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";

      networking.hostName = "hermes";
      system.stateVersion = "24.05";
    };
}
