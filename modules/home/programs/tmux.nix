{
  flake.homeModules.tmux =
    {
      pkgs,
      lib,
      ...
    }:
    let
      tmux = "${pkgs.tmux}/bin/tmux";
      tmuxState = pkgs.writeShellScriptBin "tmux-state" ''
        [ -n "$TMUX_PANE" ] || exit 0
        state="$1"
        case "$state" in
          done|error)
            seen=$(${tmux} display -p -t "$TMUX_PANE" '#{&&:#{window_active},#{session_attached}}')
            [ "$seen" = 1 ] && state=""
            ;;
        esac
        if [ -n "$state" ]; then
          ${tmux} set-option -wq -t "$TMUX_PANE" @state "$state"
        else
          ${tmux} set-option -wuq -t "$TMUX_PANE" @state
        fi
        if [ "$2" = ping ]; then
          tty=$(${tmux} display -p -t "$TMUX_PANE" '#{pane_tty}')
          printf '\a' > "$tty"
        fi
      '';
      # Git info for the status bar: the same source, settings and format as the powerlevel10k prompt (my_git_formatter
      # in .p10k.zsh). Read with gitstatusd, because `git status` can run programs named in a repo's own .git/config,
      # so just entering an untrusted folder could execute code.
      # Takes a pane id, not a path: tmux passes the command to sh, where a folder name could inject commands.
      tmuxGit = pkgs.writeShellScriptBin "tmux-git" ''
        info=$(${tmux} display -p -t "$1" '#{pid} #{pane_current_path}')
        server=''${info%% *} dir=''${info#* }
        [ -n "$dir" ] || exit 0

        # One gitstatusd per tmux server, started on first use; it exits when the server does. It keeps repos open, so
        # refreshes are cheap. The lock keeps simultaneous refreshes from mixing up their answers.
        run=$XDG_RUNTIME_DIR/tmux-git-$server
        exec 9> "$run.lock" && flock -w 5 9 || exit 0
        if [ "$(cat "/proc/$(cat "$run.pid" 2> /dev/null)/comm" 2> /dev/null)" != gitstatusd ]; then
          rm -f "$run.req" "$run.resp"
          mkfifo "$run.req" "$run.resp" || exit 0
          (
            cd /
            exec ${pkgs.gitstatus}/bin/gitstatusd -p "$server" -t $(($(nproc) * 2)) -v FATAL -s -1 -u -1 -c -1 -d -1 -m -1
          ) <> "$run.req" 1<> "$run.resp" 2> /dev/null 9>&- &
          echo $! > "$run.pid"
        fi

        # The fields are listed in `gitstatusd --help`. Skip late answers to earlier requests that timed out.
        exec 7<> "$run.req" 8<> "$run.resp"
        printf '%s\x1f%s\x1e' $$ "$dir" >&7
        f=()
        until [ "''${f[0]}" = $$ ]; do
          IFS=$'\x1f' read -rd $'\x1e' -t 5 -u 8 -a f || exit 0
        done
        [ "''${f[1]}" = 1 ] && [ "''${f[2]}" != "$HOME" ] || exit 0
        commit=''${f[3]} branch=''${f[4]} upstream=''${f[5]} action=''${f[8]} tag=''${f[17]} summary=''${f[28]}

        G="#[fg=green]" Y="#[fg=yellow]" B="#[fg=blue]" R="#[fg=red]" D="#[default]"
        out=
        # Adds a name, with the middle cut out if it's long. tmux expands this output, so # has to be doubled.
        name() {
          local n=$1
          [ ''${#n} -gt 32 ] && n="''${n:0:12}…''${n: -12}"
          out+="$G''${n//\#/##}"
        }
        # Adds a symbol and a count, unless it's zero.
        count() { [ "$3" -gt 0 ] && out+="$1$2$3"; }
        # Adds behind and ahead counts, with no space between them.
        sync() {
          count " $G" "$1" "$2"
          if [ "$2" -gt 0 ]; then count "$G" "$3" "$4"; else count " $G" "$3" "$4"; fi
        }

        if [ -n "$branch" ]; then
          name "$branch"
        elif [ -n "$tag" ]; then
          out+="$D##"
          name "$tag"
        else
          out+="$D@$G''${commit:0:8}"
        fi
        [ -n "$upstream" ] && [ "$upstream" != "$branch" ] && out+="$D:$G''${upstream//\#/##}"
        [[ $summary =~ (^|[^[:alnum:]])(wip|WIP)($|[^[:alnum:]]) ]] && out+=" ''${Y}wip"
        sync ⇣ "''${f[15]}" ⇡ "''${f[14]}"
        sync ⇠ "''${f[24]}" ⇢ "''${f[23]}" # the push remote
        count " $G" "*" "''${f[16]}"
        [ -n "$action" ] && out+=" $R$action"
        count " $R" "~" "''${f[12]}"
        count " $Y" + "''${f[10]}"
        count " $Y" ! "''${f[11]}"
        count " $B" "?" "''${f[13]}"
        printf '#[fg=brightblack] | %s' "$out"
      '';
    in
    {
      home.packages = [
        tmuxState
        tmuxGit
      ];
      programs.zsh.initContent = lib.mkAfter (builtins.readFile ./tmux-state.zsh);
      programs.tmux = {
        enable = true;
        mouse = true;
        keyMode = "vi";
        prefix = "C-Space";
        baseIndex = 1;
        sensibleOnTop = false;
        plugins = with pkgs; [
          tmuxPlugins.vim-tmux-navigator
          tmuxPlugins.yank
        ];
        extraConfig = ''
          set-option -ga terminal-overrides ",xterm*:Tc"

          # --- Sensible defaults (replaces tmuxplugin-sensible) ---
          set -g display-time 4000
          set -g status-interval 5
          bind C-p previous-window
          bind C-n next-window
          bind R source-file ~/.config/tmux/tmux.conf \; display-message "Sourced ~/.config/tmux/tmux.conf!"

          bind-key -T copy-mode-vi v send-keys -X begin-selection
          bind-key -T copy-mode-vi C-v send-keys -X rectangle-toggle
          bind-key -T copy-mode-vi y send-keys -X copy-selection-and-cancel

          bind '"' split-window -v -c "#{pane_current_path}"
          bind % split-window -h -c "#{pane_current_path}"

          bind Enter split-window -h -c "#{pane_current_path}"

          bind -n M-H previous-window
          bind -n M-L next-window

          set-option -g allow-passthrough on
          set -g set-clipboard on

          # --- Status Bar General ---
          set -g status "on"
          set -g status-style "fg=white,bg=default"
          set -g status-left-length "200"
          set -g status-right-length "200"

          # --- Windows Status Styling ---
          setw -g window-status-style "fg=magenta,bg=default"
          setw -g window-status-current-style "fg=blue,bold,bg=default"
          setw -g window-status-separator "#[fg=blue]  "

          # --- Activity state ---
          set -g focus-events on
          set -g bell-action any
          set -g visual-bell off
          setw -g window-status-bell-style none
          set-hook -g after-select-window 'if -F "#{||:#{==:#{@state},done},#{==:#{@state},error}}" "set -wu @state"'
          set-hook -g client-session-changed 'if -F "#{||:#{==:#{@state},done},#{==:#{@state},error}}" "set -wu @state"'
          setw -g window-status-format "#{?#{==:#{@state},running},#[fg=white]● ,#{?#{==:#{@state},done},#[fg=green]○ ,#{?#{==:#{@state},error},#[fg=red]● ,#{?#{==:#{@state},waiting},#[fg=yellow]● ,}}}}#[fg=magenta]#I:#W#{?window_flags,#{window_flags}, }"
          setw -g window-status-current-format "#{?#{==:#{@state},running},#[fg=white]● ,#{?#{==:#{@state},done},#[fg=green]○ ,#{?#{==:#{@state},error},#[fg=red]● ,#{?#{==:#{@state},waiting},#[fg=yellow]● ,}}}}#[fg=blue,bold]#I:#W#{?window_flags,#{window_flags}, }"

          # --- Left Side: Session & Current Window ---
          # Shows: [Session Icon] SessionName [Window Icon] WindowName
          set -g status-left "#[fg=white] #[fg=white]#S  "

          # --- Right Side: User, Host, Time, Folder ---
          # Shows: User | Host | Time | Folder
          set -g status-right "#[fg=white]#(whoami)@#H#[fg=brightblack] | #[fg=brightblack] #[fg=green]#{b:pane_current_path}#(tmux-git #{pane_id})"

          # --- Pane & Message Styling ---
          set -g pane-border-style "fg=brightblack"
          set -g pane-active-border-style "fg=brightblack"
          set -g message-style "fg=brightblack,bg=default"
        '';
      };
    };
}
