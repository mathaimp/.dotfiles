# Gemini Neon watches Claude Code and pushes back when Claude drifts.
#
# Claude Code calls `neon-watch hook` after every tool call and when Claude wants to stop.
# Every few steps, Neon gets the new user messages and a short log of what Claude did (no
# file contents or command output) and answers "ok" or "push_back". Checks run in the
# background, so a push lands on one of Claude's next steps. Any failure lets Claude carry on.

model=${NEON_WATCH_MODEL:-gemini-4-neon-medium}
every=${NEON_WATCH_EVERY:-8} # steps between checks
final_min=3                  # shorter turns get no final check
max_pushes=3                 # per user message, so the two can't argue forever

umask 077
state=${XDG_STATE_HOME:-$HOME/.local/state}/neon-watch
log=$state/log
mkdir -p "$state/sessions" "$state/empty"

rules='You supervise a coding agent (Claude) for the user. You see what the user asked and a short log of what Claude did, never the output of its steps. Keep a high-level view of what the user wants; their latest message wins.

Push back only if Claude is clearly doing something the user did not ask for and the task does not need, going in circles, or spending effort that does not move the goal forward. Reading, checking, testing and fixing what gets in the way are normal. Claude has seen more than you, so if it gives a sensible reason, accept it. If in doubt, answer "ok".

To push back, write at most two short sentences to Claude: what to stop, and what to do instead. Do not use tools.'

schema='{"type":"object","properties":{"goal":{"type":"string","description":"what the user wants, in one short sentence"},"verdict":{"type":"string","enum":["ok","push_back"]},"message":{"type":"string","description":"to Claude, empty when ok"}},"required":["goal","verdict","message"]}'

# Claude's session log (JSON lines) -> "USER: ...", "CLAUDE: ..." and "- <step>" lines
# shellcheck disable=SC2016 # jq variables
digest='
def short($n): tostring | gsub("\\s+"; " ") | if length > $n then .[:$n] + "…" else . end;
def step:
  .input as $i
  | .name + " " + (
      if .name == "Bash" then "\($i.description // "" | short(120)) `\($i.command // "" | short(160))`"
      else $i.file_path // $i.pattern // $i.query // $i.url // $i.description // $i.skill // $i | short(160)
      end);
[inputs | fromjson? | select((.isSidechain or .isMeta or .isCompactSummary) | not)] as $all
| [$all[] | select(.type == "user") | .message.content | arrays[]
    | select(.type == "tool_result" and .is_error == true) | .tool_use_id] as $failed
| [$all[]
    | if .type == "user" then
        .message.content
        | if type == "array" then [.[] | select(.type == "text") | .text] | join("\n") else . // "" end
        | select(length > 0) | "USER: " + short(1500)
      elif .type == "assistant" then
        .message.content | arrays[]
        | if .type == "text" then "CLAUDE: " + (.text | short(500))
          elif .type == "tool_use" then .id as $id | "- " + step + (if $failed | index([$id]) then " (failed)" else "" end)
          else empty end
      else empty end]
| if length > 80 then (.[:-60] | map(select(startswith("USER:"))) | .[-20:]) + ["(older steps left out)"] + .[-60:] else . end
| .[]'

read_file() { if [ -e "$1" ]; then cat "$1"; else echo "$2"; fi; }

# review <session dir> <transcript> <project> <prompt id> <time limit> [Claude's closing message]
review() {
  local dir=$1 transcript=$2 project=$3 prompt_id=$4 limit=$5 closing=${6:-}
  local offset total activity prompt answer verdict message conversation resume=()

  offset=$(read_file "$dir/offset" 0)
  total=$(wc -l < "$transcript")
  activity=$(head -n "$total" "$transcript" | tail -n "+$((offset + 1))" | jq -Rrn "$digest")
  [ -n "$activity$closing" ] || return 0

  conversation=$(read_file "$dir/conversation" "")
  if [ -n "$conversation" ]; then
    resume=(--resume "$conversation")
    prompt="New activity since your last check. Same job, same rules."
  else
    prompt="Watching Claude in $project.

$rules"
  fi
  prompt+="

$activity"
  if [ -n "$closing" ]; then
    prompt+="

Claude wants to stop here and tells the user: ${closing:0:1500}"
  fi

  # agy can leave a server running, which must not keep our locks. Without TMUX, its status
  # hooks leave the pane alone, which is showing what Claude does.
  if ! answer=$(cd "$state/empty" && env -u TMUX -u TMUX_PANE timeout "$limit" agy -p "$prompt" "${resume[@]}" --model "$model" \
    --mode plan --sandbox --output-format json --json-schema "$schema" < /dev/null 2> "$dir/error" 8>&- 9>&-) ||
    ! verdict=$(jq -er '.structured_output.verdict' <<< "$answer"); then
    # Start over with a new conversation and the whole session next time
    rm -f "$dir/conversation" "$dir/offset"
    note "$project" "check failed: $(tail -n 1 "$dir/error" | cut -c 1-200)"
    return 0
  fi

  echo "$total" > "$dir/offset"
  jq -r '.conversation_id' <<< "$answer" > "$dir/conversation"
  if [ "$verdict" = push_back ]; then
    message=$(jq -r '.structured_output.message' <<< "$answer")
    jq -n --arg prompt "$prompt_id" --arg message "$message" '$ARGS.named' > "$dir/push.new"
    mv "$dir/push.new" "$dir/push"
    note "$project" "pushed back: $message"
  else
    note "$project" "ok: $(jq -r '.structured_output.goal' <<< "$answer")"
  fi
}

note() { printf '%s  %s  %s\n' "$(date '+%F %H:%M')" "$(basename "$1")" "$2" >> "$log"; }

# Hands Neon's waiting message to Claude and shows it to the user. Fails if there is none.
deliver() {
  local dir=$1 prompt_id=$2 push pushes
  [ -e "$dir/push" ] || return 1
  push=$(cat "$dir/push")
  rm -f "$dir/push"
  # The user has said something new since: out of date
  [ "$(jq -r '.prompt' <<< "$push")" = "$prompt_id" ] || return 1
  pushes=$(read_file "$dir/pushes" 0)
  [ "$pushes" -lt "$max_pushes" ] || return 1
  echo "$((pushes + 1))" > "$dir/pushes"
  jq '{
    decision: "block",
    reason: "Neon, the supervisor the user set up to keep you on track, says: \(.message)\n\nIf that is right, change course. If the user did ask for this or the task needs it, say so in one sentence and carry on. The user'"'"'s own messages always win. If you undo anything, undo only your own edits from this task, never work that was there before.",
    systemMessage: "Neon → Claude: \(.message)"
  }' <<< "$push"
}

hook() {
  local input event session agent transcript project prompt_id active dir turn steps
  if [ -e "$state/off" ] || [ "${NEON_WATCH:-on}" = off ]; then return 0; fi
  input=$(cat)
  {
    read -r event
    read -r session
    read -r agent
    read -r transcript
    read -r project
    read -r prompt_id
    read -r active
  } < <(jq -r '.hook_event_name, .session_id, .agent_id // "", .transcript_path, .cwd, .prompt_id // "", .stop_hook_active // false' <<< "$input")
  # Subagents report to Claude, not to the user
  if [ -n "$agent" ] || [ ! -e "$transcript" ]; then return 0; fi

  dir=$state/sessions/$session
  mkdir -p "$dir"
  # Parallel tool calls run their hooks at the same time
  exec 9> "$dir/lock"
  flock 9

  if [ "$(read_file "$dir/prompt" "")" != "$prompt_id" ]; then
    echo "$prompt_id" > "$dir/prompt"
    rm -f "$dir/turn" "$dir/pushes"
  fi
  turn=$(read_file "$dir/turn" 0)   # steps since the user's last message
  steps=$(read_file "$dir/steps" 0) # steps since the last check

  if [ "$event" != Stop ]; then
    echo "$((turn + 1))" > "$dir/turn"
    echo "$((steps + 1))" > "$dir/steps"
    if deliver "$dir" "$prompt_id"; then return 0; fi
    if [ "$((steps + 1))" -ge "$every" ] && flock -n "$dir/reviewing" true; then
      echo 0 > "$dir/steps"
      setsid -f "$0" review "$dir" "$transcript" "$project" "$prompt_id" 120 \
        < /dev/null > /dev/null 2>&1 9>&-
    fi
    return 0
  fi

  # Claude wants to stop. Send it back at most once.
  if [ "$active" = true ] || [ "$turn" -lt "$final_min" ]; then return 0; fi
  exec 8> "$dir/reviewing"
  flock -w 40 8 || return 0
  if [ ! -e "$dir/push" ] && [ "$steps" -gt 0 ]; then
    echo 0 > "$dir/steps"
    review "$dir" "$transcript" "$project" "$prompt_id" 60 "$(jq -r '.last_assistant_message // ""' <<< "$input")"
  fi
  deliver "$dir" "$prompt_id" || true
}

case "${1:-}" in
  hook) hook ;;
  review) # started by the hook, in the background
    shift
    exec 8> "$1/reviewing"
    flock -n 8 || exit 0
    review "$@"
    ;;
  on)
    rm -f "$state/off"
    echo "Neon is watching Claude"
    ;;
  off)
    touch "$state/off"
    echo "Neon is off"
    ;;
  log) tail -n "${2:-20}" "$log" 2> /dev/null || echo "No checks yet" ;;
  status) if [ -e "$state/off" ]; then echo "off"; else echo "on ($model, every $every steps)"; fi ;;
  *)
    echo "usage: neon-watch on | off | status | log [lines]" >&2
    exit 1
    ;;
esac
