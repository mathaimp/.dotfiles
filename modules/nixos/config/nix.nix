{ inputs, ... }:
{
  flake.nixosModules.nix =
    {
      pkgs,
      ...
    }:
    {
      environment.systemPackages = with pkgs; [
        nix-health
        nix-index
        nix-output-monitor
        nix-prefetch-git
      ];

      nixpkgs.config.allowUnfree = true;

      nix = {
        package = pkgs.nixVersions.latest;
        gc = {
          options = "--keep 10";
          dates = "daily";
          automatic = true;
        };

        settings = {
          extra-substituters = [
            "https://nix-community.cachix.org"
            "https://claude-code.cachix.org"
          ];
          extra-trusted-public-keys = [
            "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
            "claude-code.cachix.org-1:YeXf2aNu7UTX8Vwrze0za1WEDS+4DuI2kVeWEE4fsRk="
          ];
          trusted-users = [
            "root"
            "@wheel"
          ];
          sandbox = true;
          auto-optimise-store = true;
          allowed-users = [
            "root"
            "@wheel"
          ];
          experimental-features = [ "nix-command flakes" ];
          http-connections = 50;
          warn-dirty = false;
          log-lines = 50;

          # Limit build parallelism
          max-jobs = 2; # concurrent derivations
          cores = 6; # threads per derivation
        };

        # Run builds at low priority so the desktop stays responsive
        daemonCPUSchedPolicy = "batch";
        daemonIOSchedClass = "idle";
      };

      # Hard resource caps for everything the nix daemon builds
      systemd.services.nix-daemon.serviceConfig = {
        CPUQuota = "800%"; # at most 8 of 16 threads
        MemoryHigh = "8G"; # throttle above this
        MemoryMax = "10G"; # OOM-kill builds above this
        Nice = 10;
      };

      # System AutoUpgrade
      system.autoUpgrade = {
        enable = true;
        flake = inputs.self.outPath;
        flags = [
          "-L" # print build logs
        ];
        dates = "05:00";
        randomizedDelaySec = "45min";
      };
    };
}
