{
  # `network-sync` keeps saved networks the same on every machine, through the encrypted
  # networks.yaml in the private nix-secrets repo. How it decides what to change: network-sync.py.
  flake.nixosModules.network-sync =
    { lib, pkgs, ... }:
    {
      environment.systemPackages = [
        (pkgs.writers.writePython3Bin "network-sync" {
          flakeIgnore = [ "E501" ];
          makeWrapperArgs = [
            "--prefix"
            "PATH"
            ":"
            (lib.makeBinPath [
              pkgs.git
              pkgs.sops
            ])
          ];
        } (builtins.readFile ./network-sync.py))
      ];
    };
}
