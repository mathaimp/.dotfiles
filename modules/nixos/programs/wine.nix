{
  flake.nixosModules.wine =
    {
      pkgs,
      ...
    }:
    {
      # Wine never registers itself for file types. This also stops it adding menu entries for installed Windows programs.
      environment.sessionVariables.WINEDLLOVERRIDES = "winemenubuilder.exe=d";

      services.ratbagd.enable = true;

      programs.steam = {
        enable = true;
        remotePlay.openFirewall = true;
        dedicatedServer.openFirewall = true;
      };

      environment.systemPackages = with pkgs; [
        piper
      ];

    };
}
