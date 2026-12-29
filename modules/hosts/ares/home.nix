{ self, ... }:
{
  flake.homeModules.mathai-ares = {
    imports = [
      self.homeModules.common-bundle
      self.homeModules.desktop-bundle
      self.homeModules.development-bundle
      self.homeModules.office-bundle
      self.homeModules.shell-bundle

      self.homeModules.hyprland
      self.homeModules.quickshell
      self.homeModules.hyprlock
      self.homeModules.hypridle
      self.homeModules.wlogout
      # self.homeModules.niri

      self.homeModules.firefox
      self.homeModules.spotify
      self.homeModules.yazi

      self.homeModules.rclone
    ];
    preferences.quickshell.keepAwake = true;
    home.stateVersion = "24.05";
  };
}
