{ inputs, ... }:
{
  # Gemini Neon supervises Claude Code: see neon-watch.sh. The hooks that call it are in
  # ~/.claude/settings.json, which Claude Code edits itself, so they aren't managed here.
  flake.homeModules.neon-watch =
    { config, pkgs, ... }:
    {
      home.packages = [
        (pkgs.writeShellApplication {
          name = "neon-watch";
          runtimeInputs = [
            inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.antigravity-cli
            pkgs.coreutils
            pkgs.findutils
            pkgs.git
            pkgs.gnugrep
            pkgs.gnused
            pkgs.jq
            pkgs.util-linux # flock, setsid
          ];
          text = builtins.readFile ./neon-watch.sh;
        })
      ];

      # The user's own rules for Neon. A link to this folder, so edits work without a rebuild.
      xdg.configFile."neon-watch/rules.md".source =
        config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.dotfiles/modules/home/programs/neon-watch/rules.md";
    };
}
