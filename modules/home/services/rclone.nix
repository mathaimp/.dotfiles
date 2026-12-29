{
  flake.homeModules.rclone =
    {
      pkgs,
      ...
    }:
    {
      home.packages = [ pkgs.rclone ];
    };
}
