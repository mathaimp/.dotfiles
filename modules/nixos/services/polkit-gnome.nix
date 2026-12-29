{
  flake.nixosModules.polkit-gnome =
    {
      pkgs,
      ...
    }:
    {
      environment.systemPackages = with pkgs; [
        polkit_gnome
        libsecret
      ];

      systemd = {
        user.services.polkit-gnome-authentication-agent-1 = {
          description = "polkit-gnome-authentication-agent-1";
          wantedBy = [ "graphical-session.target" ];
          wants = [ "graphical-session.target" ];
          after = [ "graphical-session.target" ];
          partOf = [ "graphical-session.target" ];
          # Logging out takes the display away before the session target stops, so the agent fails until the next
          # login. With the default limit systemd gives up after five tries and a quick re-login has no agent.
          startLimitIntervalSec = 0;
          serviceConfig = {
            Type = "simple";
            ExecStart = "${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1";
            Restart = "on-failure";
            RestartSec = 1;
            TimeoutStopSec = 10;
          };
        };
      };

      security = {
        polkit.enable = true;
      };

    };
}
