{
  # Default applications. Anything not listed falls back to whichever installed app claims the type.
  # Apps can't change these for good: a rebuild puts this list back.
  flake.homeModules.mimeApps =
    { pkgs, ... }:
    let
      editor = "nvim.desktop"; # desktopEntries.nix
      browser = "firefox.desktop";
      player = "vlc.desktop";
      spreadsheet = "calc.desktop";
    in
    {
      xdg = {
        mimeApps = {
          enable = true;

          # Each app becomes the default for every type it supports; the first one listed wins.
          defaultApplicationPackages = with pkgs; [
            loupe
            evince
            vlc
            nautilus # folders and archives
          ];

          # These win over the packages above.
          defaultApplications = {
            "text/*" = editor;
            "application/json" = editor;
            "application/toml" = editor;
            "application/xml" = editor;
            "application/yaml" = editor;
            "application/x-shellscript" = editor;
            "application/x-zerosize" = editor; # empty files

            # VLC lists some formats only under old type names (.mkv, for one).
            "audio/*" = player;
            "video/*" = player;

            "text/csv" = spreadsheet;
            "text/tab-separated-values" = spreadsheet;

            "text/html" = browser;
            "application/xhtml+xml" = browser;
            "x-scheme-handler/http" = browser;
            "x-scheme-handler/https" = browser;

            # Links that open an app. The apps register these themselves, but only until the next rebuild.
            "x-scheme-handler/claude-cli" = "claude-code-url-handler.desktop";
            "x-scheme-handler/discord" = "vesktop.desktop";
            "x-scheme-handler/rpi-imager" = "com.raspberrypi.rpi-imager-uri-handler.desktop";
            "x-scheme-handler/t3code" = "com.t3tools.T3Code.desktop";
          };
        };

        # Apps that set themselves as a default replace the link with a plain file, which would block the next
        # activation.
        configFile."mimeapps.list".force = true;
        dataFile."applications/mimeapps.list".force = true;
      };
    };
}
