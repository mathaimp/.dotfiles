{
  flake.nixosModules.sleep = {
    services = {
      # Enable the ACPI daemon.
      acpid.enable = true;

      # Extra config options for systemd-logind.
      logind.settings.Login = {
        HandlePowerKey = "suspend";
        # Not hibernate: when it fails, the Nvidia driver blocks every retry and the laptop stays awake in the bag.
        HandleLidSwitch = "suspend";
        HandleLidSwitchExternalPower = "suspend";
      };

      # Enable Upower, a DBus service that provides power management support to applications.
      upower = {
        enable = true;
        percentageLow = 10;
        percentageCritical = 5;
        percentageAction = 3;
        criticalPowerAction = "Hibernate";
      };

    };
  };
}
