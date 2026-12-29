# Gemini Neon watches Claude Code and pushes back when Claude drifts.
#
# Claude Code calls `neon-watch hook` when the user sends a message, after every tool call and
# when Claude wants to stop. Every few steps, or when several fail in a row, Neon gets the new
# user messages, a short log of what Claude did and the size of the changes (no file contents or
# command output) and answers "ok" or "push_back". When Claude wants to stop, Neon also compares
# the work with what the user asked for. Checks run in the background, so a push lands on one of
# Claude's next steps. Any failure lets Claude carry on.
#
# The user's own rules: ~/.config/neon-watch/rules.md, and .claude/neon.md in a project.

model=${NEON_WATCH_MODEL:-gemini-4-neon-medium}
every=${NEON_WATCH_EVERY:-8} # steps between checks
max_fails=3                  # failed steps in a row that start a check right away
final_min=3                  # shorter turns get no final check
max_pushes=3                 # per user message, so the two can't argue forever

umask 077
state=${XDG_STATE_HOME:-$HOME/.local/state}/neon-watch
log=$state/log
mkdir -p "$state/sessions" "$state/empty"

rules='You supervise a coding agent (Claude) for the user. You see what the user asked, a short log of what Claude did and the size of the changes, never the output of its steps. Keep a high-level view of what the user wants; their latest message wins.

Push back only if Claude is clearly doing something the user did not ask for and the task does not need, going in circles, or spending effort that does not move the goal forward. Changes far bigger than the task needs are a sign of that. Reading, checking, testing and fixing what gets in the way are normal. Claude has seen more than you, so if it gives a sensible reason, accept it. If in doubt, answer "ok".

To push back, write at most two short sentences to Claude: what to stop, and what to do instead. Do not use tools.'

stuck="Claude's last $max_fails steps all failed. If it keeps trying the same thing, push back and suggest another way, or asking the user. If it is already trying something different, answer \"ok\"."

finish='Compare the work with everything the user asked for. Push back if a part of the request is clearly missing and Claude does not say why, or if Claude says it ran or tested something and none of its steps can have done that. Name exactly what is missing, and never ask for more than the user did. Stopping is fine when Claude answered a question, asks the user something, waits for work in the background, or says what it left out and why. Steps can be missing from the log, so if in doubt, answer "ok".'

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
# What the user wrote, or what Claude Code reports in their name when background work is done
def said:
  if type == "array" then [.[] | select(.type == "text") | .text] | join("\n") else . // "" end
  | if startswith("<task-notification>") then "- background work: " + ((gsub("\\s+"; " ") | capture("<summary>(?<s>.*?)</summary>") | .s) // "finished" | short(160))
    elif length > 0 and (startswith("<local-command-stdout>") | not) then "USER: " + short(3000)
    else empty end;
[inputs | fromjson? | select((.isSidechain or .isMeta or .isCompactSummary) | not)] as $all
| [$all[] | select(.type == "user") | .message.content | arrays[]
    | select(.type == "tool_result" and .is_error == true) | .tool_use_id] as $failed
| [$all[]
    | if .type == "user" then .message.content | said
      # Messages that arrive while Claude is working
      elif .type == "attachment" then .attachment | select(.type == "queued_command") | .prompt | said
      elif .type == "assistant" then
        .message.content | arrays[]
        | if .type == "text" then "CLAUDE: " + (.text | short(500))
          elif .type == "tool_use" then .id as $id | "- " + step + (if $failed | index([$id]) then " (failed)" else "" end)
          else empty end
      else empty end]
| if length > 80 then (.[:-60] | map(select(startswith("USER:"))) | .[-20:]) + ["(older steps left out)"] + .[-60:] else . end
| .[]'

# Two outputs of `line_counts`, before and now -> "- <file> +<added> -<removed>" lines
# shellcheck disable=SC2016 # jq variables
size='
def counts: split("\n") | map(select(length > 0) | split("\t") | {(.[2:] | join("\t")): .[:2] | map(tonumber? // 0)}) | add // {};
($before | counts) as $old | ($now | counts) as $new
| [($old + $new | keys[]) as $file
    | ($old[$file] // [0, 0]) as $o | ($new[$file] // [0, 0]) as $n | select($o != $n or ($old | has($file) | not))
    # Undoing a line that was added before counts as removing it, and the other way round
    | [$n[0] - $o[0], $n[1] - $o[1]] as [$a, $r]
    | {$file, added: ([$a, 0] | max) + ([-$r, 0] | max), removed: ([$r, 0] | max) + ([-$a, 0] | max)}]
| sort_by(-.added - .removed)
| def total: "+\(map(.added) | add) -\(map(.removed) | add)";
  if length == 0 then "none"
  else "\(length) files, \(total) lines", (.[:30][] | "- \(.file) +\(.added) -\(.removed)"), (.[30:] | select(length > 0) | "- \(length) more files \(total)")
  end'

read_file() { if [ -e "$1" ]; then cat "$1"; else echo "$2"; fi; }

# line_counts <repository> <commit>: added, removed and name of every file that differs from it
line_counts() {
  local git=(timeout 5 git --no-optional-locks -C "$1" -c core.quotePath=false)
  "${git[@]}" diff --numstat --ignore-submodules=dirty "$2" -- || return 1
  # New files that git doesn't know yet, without big or binary ones
  (cd "$1" && "${git[@]}" ls-files -z --others --exclude-standard |
    timeout 5 find -files0-from - -maxdepth 0 -type f -size -1024k -exec grep -IcHZ '' {} + |
    tr '\0' '\t' | sed -E 's/^(.*)\t([0-9]+)$/\2\t0\t\1/') ||
    [ $? -ne 124 ] # out of time; grep also "fails" when it finds nothing to count
}

# Remembers what the project looks like, to tell later what changed
save_start() {
  local dir=$1 project=$2 repo commit
  rm -f "$dir/repo" "$dir/commit" "$dir/before"
  repo=$(git -C "$project" rev-parse --show-toplevel 2> /dev/null) || return 0
  # A repository without commits is compared with an empty one
  commit=$(git -C "$repo" rev-parse -q --verify HEAD || git -C "$repo" hash-object -t tree /dev/null)
  line_counts "$repo" "$commit" > "$dir/before" 2> /dev/null || return 0
  echo "$commit" > "$dir/commit"
  echo "$repo" > "$dir/repo"
}

changes() {
  local dir=$1
  [ -e "$dir/repo" ] || return 0
  line_counts "$(cat "$dir/repo")" "$(cat "$dir/commit")" > "$dir/now" 2> /dev/null || return 0
  echo "Files changed in the project since the user's last message (by Claude, but maybe also by the user, another agent or a git command): $(jq -nr --rawfile before "$dir/before" --rawfile now "$dir/now" "$size")"
}

# The user's rules, then those of the project
user_rules() {
  local dir=$1
  read_file "${XDG_CONFIG_HOME:-$HOME/.config}/neon-watch/rules.md" ""
  while [ "$dir" != / ] && [ "$dir" != . ] && [ ! -e "$dir/.claude/neon.md" ]; do dir=$(dirname "$dir"); done
  read_file "$dir/.claude/neon.md" ""
}

# ask_neon <session dir> <time limit> <what to add> <field> [agy options]: that field of Neon's
# answer, in the one conversation it has per Claude session. Sends what happened since the last one.
ask_neon() {
  local dir=$1 limit=$2 extra=$3 field=$4 transcript project offset total activity own prompt answer conversation resume=()
  shift 4
  { read -r transcript && read -r project; } < "$dir/session"

  offset=$(read_file "$dir/offset" 0)
  total=$(wc -l < "$transcript")
  activity=$(head -n "$total" "$transcript" | tail -n "+$((offset + 1))" | jq -Rrn "$digest")
  # The system limits how long a prompt can be
  if [ "${#activity}" -gt 60000 ]; then activity="(older steps left out)"$'\n'"${activity: -60000}"; fi

  conversation=$(read_file "$dir/conversation" "")
  if [ -n "$conversation" ]; then
    resume=(--resume "$conversation")
    prompt="New activity since your last answer. Same job, same rules."
  else
    prompt="Watching Claude in $project."$'\n\n'"$rules"
  fi
  own=$(user_rules "$project")
  if [ "$own" != "$(read_file "$dir/rules" "")" ]; then
    prompt+=$'\n\n'"The user's own rules, as they are now. Also push back if Claude clearly breaks one, unless the user asked for that:"$'\n'"${own:-(none)}"
  fi
  prompt+=$'\n\n'"${activity:-(no new activity)}"$'\n\n'"$(changes "$dir")"$'\n\n'"$extra"

  # agy can leave a server running, which must not keep our locks. Without TMUX, its status
  # hooks leave the pane alone, which is showing what Claude does.
  if ! answer=$(cd "$state/empty" && env -u TMUX -u TMUX_PANE timeout "$limit" agy -p "$prompt" "${resume[@]}" --model "$model" \
    --mode plan --sandbox --output-format json "$@" < /dev/null 2> "$dir/error" 8>&- 9>&-) ||
    ! jq -er "$field" <<< "$answer"; then
    # Start over with a new conversation and the whole session next time
    rm -f "$dir/conversation" "$dir/offset" "$dir/rules"
    note "$project" "check failed: $(tail -n 1 "$dir/error" | cut -c 1-200)"
    return 1
  fi
  echo "$total" > "$dir/offset"
  echo "$own" > "$dir/rules"
  jq -r '.conversation_id' <<< "$answer" > "$dir/conversation"
}

# review <session dir> <id of the user's message> <time limit> [what to add]
review() {
  local dir=$1 prompt_id=$2 answer project message
  answer=$(ask_neon "$dir" "$3" "${4:-}" .structured_output --json-schema "$schema") || return 0
  project=$(tail -n 1 "$dir/session")
  if [ "$(jq -r '.verdict' <<< "$answer")" = push_back ]; then
    message=$(jq -r '.message' <<< "$answer")
    jq -n --arg prompt "$prompt_id" --arg message "$message" '$ARGS.named' > "$dir/push.new"
    mv "$dir/push.new" "$dir/push"
    note "$project" "pushed back: $message"
  else
    note "$project" "ok: $(jq -r '.goal' <<< "$answer")"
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
    reason: "Neon, the supervisor the user set up to keep you on track, says: \(.message)\n\nIf that is right, act on it. If the user did ask for this or the task needs it, or Neon missed something you did, say so in one sentence and carry on. The user'"'"'s own messages always win. If you undo anything, undo only your own edits from this task, never work that was there before.",
    systemMessage: "Neon → Claude: \(.message)"
  }' <<< "$push"
}

hook() {
  local input event session agent transcript project prompt_id active background dir turn steps fails extra closing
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
    read -r background
  } < <(jq -r '.hook_event_name, .session_id, .agent_id // "", .transcript_path, .cwd, .prompt_id // "", .stop_hook_active // false, (.prompt // "" | startswith("<task-notification>"))' <<< "$input")
  # Subagents report to Claude, not to the user
  if [ -n "$agent" ]; then return 0; fi

  dir=$state/sessions/$session
  mkdir -p "$dir"
  # Parallel tool calls run their hooks at the same time
  exec 9> "$dir/lock"
  flock 9

  if [ "$(read_file "$dir/prompt" "")" != "$prompt_id" ] || [ ! -e "$dir/session" ]; then
    echo "$prompt_id" > "$dir/prompt"
    rm -f "$dir/turn" "$dir/fails"
    # Finished background work also arrives as a new prompt, but the user said nothing new
    if [ "$background" != true ] || [ ! -e "$dir/session" ]; then
      echo "$prompt_id" > "$dir/message"
      printf '%s\n' "$transcript" "$project" > "$dir/session"
      rm -f "$dir/pushes"
      save_start "$dir" "$project"
    fi
  fi
  prompt_id=$(cat "$dir/message")
  # The log doesn't exist yet at the first message
  if [ "$event" = UserPromptSubmit ] || [ ! -e "$transcript" ]; then return 0; fi
  turn=$(read_file "$dir/turn" 0)   # steps since Claude last started working
  steps=$(read_file "$dir/steps" 0) # steps since the last check
  fails=$(read_file "$dir/fails" 0) # failed steps in a row

  if [ "$event" != Stop ]; then
    steps=$((steps + 1))
    if [ "$event" = PostToolUseFailure ]; then fails=$((fails + 1)); else fails=0; fi
    echo "$((turn + 1))" > "$dir/turn"
    echo "$steps" > "$dir/steps"
    echo "$fails" > "$dir/fails"
    if deliver "$dir" "$prompt_id"; then return 0; fi
    extra=
    if [ "$fails" -ge "$max_fails" ]; then extra=$stuck; fi
    if { [ -n "$extra" ] || [ "$steps" -ge "$every" ]; } && flock -n "$dir/reviewing" true; then
      echo 0 > "$dir/steps"
      echo 0 > "$dir/fails"
      setsid -f "$0" review "$dir" "$prompt_id" 120 "$extra" < /dev/null > /dev/null 2>&1 9>&-
    fi
    return 0
  fi

  # Claude wants to stop. Send it back at most once.
  if [ "$active" = true ] || [ "$turn" -lt "$final_min" ]; then return 0; fi
  exec 8> "$dir/reviewing"
  flock -w 40 8 || return 0
  if [ ! -e "$dir/push" ]; then
    echo 0 > "$dir/steps"
    closing=$(jq -r '.last_assistant_message // "" | if length > 4000 then .[:4000] + "… (cut off here)" else . end' <<< "$input")
    review "$dir" "$prompt_id" 60 "Claude wants to stop here and tells the user:"$'\n'"$closing"$'\n\n'"$finish"
  fi
  deliver "$dir" "$prompt_id" || true
}

# Lets the user ask Neon about the Claude session they last gave work to in this folder
ask() {
  local question=$1 session project dir=
  for session in "$state"/sessions/*/session; do
    if [ ! -e "$session" ] || [ ! -e "$(head -n 1 "$session")" ]; then continue; fi
    project=$(tail -n 1 "$session")
    if [[ $PWD/ != "$project"/* && $project/ != "$PWD"/* ]]; then continue; fi
    session=$(dirname "$session")
    if [ -z "$dir" ] || [ "$session/prompt" -nt "$dir/prompt" ]; then dir=$session; fi
  done
  if [ -z "$dir" ]; then
    echo "Neon hasn't seen a Claude session in this folder yet" >&2
    return 1
  fi
  exec 8> "$dir/reviewing"
  if ! flock -w 120 8; then
    echo "Neon is still busy with a check, try again in a moment" >&2
    return 1
  fi
  ask_neon "$dir" 60 "This time the user themselves asks you something. Answer them, not Claude, in a few short sentences of plain text. Say so if you can't know it from what you see. Do not use tools. The user asks: $question" .response || {
    echo "Neon didn't answer: $(tail -n 1 "$dir/error")" >&2
    return 1
  }
}

case "${1:-}" in
  hook) hook ;;
  review) # started by the hook, in the background
    shift
    exec 8> "$1/reviewing"
    flock -n 8 || exit 0
    review "$@"
    ;;
  ask)
    shift
    ask "${*:-How is this going? Is Claude on track, and is anything missing?}"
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
    echo 'usage: neon-watch ask ["question"] | on | off | status | log [lines]' >&2
    exit 1
    ;;
esac
