{ self, ... }:
{
  flake.nixosModules.hyprland = {
    imports = [
      self.nixosModules.nautilus
      self.nixosModules.gdm
      self.nixosModules.polkit-gnome
    ];
    programs.hyprland = {
      enable = true;
      xwayland.enable = true;
    };

    # Where apps keep their logins; unlocked with the password at login. The GNOME module turns it on too, but
    # Hyprland shouldn't depend on that.
    services.gnome.gnome-keyring.enable = true;
    programs.seahorse.enable = true; # view and edit saved logins, change the keyring password

    services = {
      gvfs.enable = true;
      devmon.enable = true;
      upower.enable = true;
    };
  };
}
