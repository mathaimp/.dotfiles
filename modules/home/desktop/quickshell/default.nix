_: {
  flake.homeModules.quickshell =
    {
      config,
      lib,
      osConfig,
      pkgs,
      ...
    }:
    let
      colors = osConfig.lib.stylix.colors.withHashtag;
    in
    {
      options.preferences.quickshell.keepAwake = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Whether the bar's keep-awake switch starts on, so the system doesn't dim, lock or suspend when idle.";
      };

      config = {
        home.packages = [
          # External monitor brightness over DDC/CI (config/Brightness.qml).
          pkgs.ddcutil
          # BlueZ pairing agent, driven by config/BluetoothAgent.qml over stdio.
          (pkgs.writers.writePython3Bin "qs-bt-agent" {
            libraries = [ pkgs.python3Packages.dbus-fast ];
            flakeIgnore = [
              "E501"
              "F722" # dbus-fast type signatures look like bad annotations
              "F821"
            ];
          } (builtins.readFile ./bt-agent.py))
        ];

        programs.quickshell = {
          enable = true;
          configs.default = ./config;
          activeConfig = "default";
          systemd.enable = true;
        };

        # Read by config/Theme.qml.
        xdg.configFile."quickshell/theme.json".text = builtins.toJSON {
          bg = colors.base00;
          container = colors.base01;
          surface = colors.base02;
          fg = colors.base05;
          muted = colors.base03;
          accent = colors.base0D;
          occupied = colors.base0F;
          warning = colors.base0A;
          critical = colors.base08;
          font = osConfig.stylix.fonts.sansSerif.name;
          # Lucide icon font (see config/Glyphs.qml).
          iconFont = "${pkgs.lucide}/share/fonts/truetype/Lucide.ttf";
        };

        # Read by config/Caffeine.qml.
        xdg.configFile."quickshell/settings.json".text = builtins.toJSON {
          inherit (config.preferences.quickshell) keepAwake;
        };

        systemd.user.services.quickshell = {
          Unit = {
            PartOf = [ "graphical-session.target" ];
            # Keep retrying: a quick re-login otherwise hits the restart limit and has no bar (see polkit-gnome.nix).
            StartLimitIntervalSec = 0;
          };
          Service = {
            RestartSec = 1;
            # Render on the AMD iGPU via Mesa only; otherwise glvnd also loads the Nvidia EGL driver (~34 MB).
            Environment = [
              "__EGL_VENDOR_LIBRARY_FILENAMES=/run/opengl-driver/share/glvnd/egl_vendor.d/50_mesa.json"
            ];
          };
        };
      };
    };
}
