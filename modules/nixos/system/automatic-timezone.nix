{
  flake.nixosModules.automatic-timezone = {
    services.automatic-timezoned.enable = true;

    # GeoClue only answers once an allowed agent is running. automatic-timezoned starts the demo agent, but the GNOME
    # module turns off the option that allows it, so every request timed out.
    services.geoclue2.whitelistedAgents = [
      "gnome-shell"
      "geoclue-demo-agent"
    ];
  };
}
