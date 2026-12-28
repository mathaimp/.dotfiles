{ inputs, ... }:
{
  # Gemini Neon supervises Claude Code: see neon-watch.sh. The hooks that call it are in
  # ~/.claude/settings.json, which Claude Code edits itself, so they aren't managed here.
  flake.homeModules.neon-watch =
    { pkgs, ... }:
    {
      home.packages = [
        (pkgs.writeShellApplication {
          name = "neon-watch";
          runtimeInputs = [
            inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.antigravity-cli
            pkgs.coreutils
            pkgs.jq
            pkgs.util-linux # flock, setsid
          ];
          text = builtins.readFile ./neon-watch.sh;
        })
      ];
    };
}
