{ inputs, ... }:
{
  # Git worktrees + agents in tmux: every task gets its own worktree and window.
  flake.homeModules.workmux =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      workmux = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.workmux;
      colors = config.lib.stylix.colors.withHashtag;
      muted = "#7b88a1"; # Nord has no readable grey between base03 and base04
      popup = "display-popup -E -w 90% -h 85% -d '#{pane_current_path}'";
      skills = [
        "coordinator"
        "merge"
        "open-pr"
        "rebase"
        "workmux"
        "worktree"
      ];
    in
    {
      home.packages = [ workmux ];
      programs.zsh.shellAliases.wm = "workmux";

      xdg.configFile."workmux/config.yaml".source =
        (pkgs.formats.yaml { }).generate "workmux-config.yaml"
          {
            agent = "claude"; # `-a agy` for Antigravity
            panes = [
              {
                command = "<agent>";
                focus = true;
              }
            ];
            # Permissions granted in one worktree count in all of them
            files.symlink = [ ".claude/settings.local.json" ];

            nerdfont = true;
            auto_update_check = false;

            # tmux.nix already shows the state in the window list. Same dots here.
            status_format = false;
            status_icons = {
              working = "#[fg=white]●#[fg=default]";
              waiting = "#[fg=yellow]●#[fg=default]";
              done = "#[fg=green]○#[fg=default]";
            };
            theme = {
              mode = "dark";
              custom = {
                current_row_bg = colors.base01;
                highlight_row_bg = colors.base02;
                current_worktree_fg = colors.base0D;
                dimmed = muted;
                text = colors.base04;
                border = colors.base03;
                help_border = colors.base03;
                help_muted = muted;
                header = colors.base0D;
                keycap = colors.base0C;
                info = colors.base0C;
                success = colors.base0B;
                warning = colors.base0A;
                danger = colors.base08;
                accent = colors.base0D;
              };
            };
          };

      # Lets Claude start and steer other agents: /worktree, /coordinator, /merge, ...
      home.file =
        lib.genAttrs' skills (
          name: lib.nameValuePair ".claude/skills/${name}" { source = "${workmux}/share/skills/workmux/${name}"; }
        )
        // {
          # Claude's hooks are in ~/.claude/settings.json, which Claude edits itself
          ".gemini/config/hooks.json".source =
            let
              hook = command: {
                type = "command";
                command = "${command} >/dev/null 2>&1 || true; printf '{}\\n'";
              };
            in
            (pkgs.formats.json { }).generate "antigravity-hooks.json" {
              workmux-status = {
                PreInvocation = [
                  (hook "workmux register-agent")
                  (hook "workmux set-window-status working")
                ];
                Stop = [ (hook "workmux set-window-status done") ];
              };
              tmux-state = {
                PreInvocation = [ (hook "tmux-state running") ];
                Stop = [ (hook "tmux-state done ping") ];
              };
            };
        };

      # On first use workmux offers to install its hooks and skills into every agent it
      # finds. They are set up here and in ~/.claude/settings.json, so answer "no" for it.
      home.activation.workmuxSetup =
        let
          answers = (pkgs.formats.json { }).generate "workmux-setup.json" {
            declined = [
              "agy"
              "claude"
              "codex"
              "gemini"
              "opencode"
              "pi"
            ];
            declined_skills = [
              "claude"
              "opencode"
              "pi"
            ];
          };
        in
        lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          file="${config.xdg.stateHome}/workmux/setup.json"
          [ -e "$file" ] || run install -Dm644 ${answers} "$file"
        '';

      programs.tmux.extraConfig = lib.mkAfter ''

        # --- Agents (workmux) ---
        set -g popup-border-lines rounded
        set -g popup-border-style "fg=brightblack"
        set -g popup-style "bg=default,fg=default"
        # All agents: read, answer, jump
        bind a ${popup} "workmux dashboard"
        # What the agent here changed
        bind v ${popup} "workmux dashboard --diff"
        # New task: write a prompt, get a worktree with Claude on it
        bind N ${popup} "workmux add --auto-name --prompt-editor"
        # Next agent that is done or waiting for you
        bind u run-shell "workmux last-done"
        bind b run-shell "workmux sidebar"
      '';
    };
}
