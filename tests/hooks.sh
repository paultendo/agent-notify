#!/usr/bin/env bash
# shellcheck disable=SC2016  # the commands in the test values must stay unexpanded
# Hook setup, the notifications agents send, and that neither they nor a project's file can run anything.
# Runs in a throwaway home, with stand-ins for everything that shows or plays something.
set -euo pipefail

script="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/agent-notify"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" OUT="$tmp/out" CODEX_SILENT=1 CODEX_NOTIFY_EVENT_TYPES='*'
unset CODEX_NOTIFY_WEBHOOK CODEX_NOTIFY_HOOK CODEX_NOTIFY_AGENT_NAME CODEX_NOTIFY_QUIET CODEX_NOTIFY_SAY CODEX_NOTIFY_THROTTLE CODEX_NOTIFY_MIN_DURATION
mkdir -p "$tmp/bin" "$tmp/project"
for name in terminal-notifier osascript afplay notify-send say espeak paplay aplay; do
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" %s "$@" >> "$OUT.%s"\n' "$name" "$name" > "$tmp/bin/$name"
  chmod +x "$tmp/bin/$name"
done
export PATH="$tmp/bin:$PATH"

fail() { echo "FAIL: $1" >&2; exit 1; }
has() { [[ "$1" == *"$2"* ]] || fail "$3: expected '$2' in: $1"; }
send() { printf '%s' "$1" | "$script" 2>&1; }

# --- setup: the shape both agents document, once, with everything else kept
for agent in claude:Stop gemini:AfterAgent; do
  name="${agent%%:*}" event="${agent##*:}" file="$tmp/.${agent%%:*}/settings.json"
  mkdir -p "${file%/*}"
  # What 1.2.0 wrote, beside a setting and a hook of the user's own
  printf '{"theme":"dark","hooks":{"%s":[{"type":"command","command":"/x/agent-notify"},{"hooks":[{"type":"command","command":"mine"}]}]}}' "$event" > "$file"
  "$script" "--setup-$name" > /dev/null
  has "$("$script" "--setup-$name")" "already configured" "$name second setup"
  python3 - "$file" "$event" <<'PY' || fail "$name settings"
import json, sys
settings = json.load(open(sys.argv[1]))
assert settings["theme"] == "dark"
for event, others in ((sys.argv[2], 1), ("Notification", 0)):
    groups = settings["hooks"][event]
    assert len(groups) == others + 1 and all("hooks" in g for g in groups), groups
    assert "agent-notify" in groups[-1]["hooks"][0]["command"]
PY
  printf '{"theme":"dark", // mine\n}' > "$file"
  if "$script" "--setup-$name" > /dev/null 2>&1; then fail "$name accepted settings it cannot read"; fi
  has "$(cat "$file")" '// mine' "$name settings it cannot read stay as they were"
done

# --- what the agents send
out="$(send '{"hook_event_name":"Notification","session_id":"s","cwd":"'"$tmp/project"'","message":"Claude needs your permission to use Bash","notification_type":"permission_prompt"}')"
has "$out" "Claude: Claude needs your permission to use Bash" "Claude permission prompt"
out="$(send '{"hook_event_name":"Notification","session_id":"s","cwd":"'"$tmp/project"'","message":"Allow write_file?","notification_type":"ToolPermission","details":{}}')"
has "$out" "Gemini: Allow write_file?" "Gemini permission prompt"
codex_asks='{"hook_event_name":"PermissionRequest","session_id":"s","turn_id":"t","cwd":"'"$tmp/project"'","tool_name":"Bash","tool_input":{"command":"npm install"}}'
codex_done='{"hook_event_name":"Stop","session_id":"s","turn_id":"t","cwd":"'"$tmp/project"'","last_assistant_message":"Done"}'
has "$(send "$codex_asks")" "Codex: Needs your permission to use Bash -- npm install" "Codex permission request"
has "$(send "$codex_done")" "Codex: Done" "Codex finished turn"
[[ -z "$(CODEX_NOTIFY_EVENT_TYPES=approval-required send "$codex_done")" ]] || fail "Codex event types"
# Both routes set up: the older one speaks for a turn the hook hasn't told of, and only then
old_route() { "$script" '{"type":"agent-turn-complete","thread-id":"s","turn-id":"'"$1"'","cwd":"/","input-messages":["hi"],"last-assistant-message":"Done"}' 2>&1 < /dev/null; }
[[ -z "$(old_route t)" ]] || fail "told twice of one turn"
has "$(old_route another)" "Codex: Done" "the older route without a trusted hook"
mkdir -p "$tmp/.codex"
echo 'approvals_reviewer = "auto_review"' > "$tmp/.codex/config.toml"
[[ -z "$(send "$codex_asks")" ]] || fail "told the user of a request Codex's own reviewer answers"
rm "$tmp/.codex/config.toml"
export CODEX_NOTIFY_LOG=1
send '{"hook_event_name":"Stop","session_id":"s","cwd":"'"$tmp/project"'","last_assistant_message":"Done"}' > /dev/null
has "$(tail -1 "$tmp/.codex/notify.log")" "[completion]" "Stop is a completion"
send '{"hook_event_name":"Notification","session_id":"s","cwd":"'"$tmp/project"'","message":"Waiting","notification_type":"idle_prompt"}' > /dev/null
has "$(tail -1 "$tmp/.codex/notify.log")" "[question]" "an idle prompt is a question"

# A title and message, from a caller that leaves stdin open
mkfifo "$tmp/open"
exec 3<> "$tmp/open"
"$script" "Hello" "there" <&3 2> /dev/null &
waiting=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do kill -0 "$waiting" 2> /dev/null || break; sleep 0.5; done
if kill "$waiting" 2> /dev/null; then fail "a title and message waited for stdin"; fi
exec 3>&-

# --- a project's file is read, not run
cat > "$tmp/project/.agent-notify.env" <<EOF
CODEX_NOTIFY_SAY_VOICE=\$(touch $tmp/ran)
CODEX_NOTIFY_SAY_RATE=1; touch $tmp/ran
CODEX_NOTIFY_THROTTLE=a[\$(touch $tmp/ran)]
CODEX_NOTIFY_MIN_DURATION='a[\$(touch $tmp/ran)]'
CODEX_NOTIFY_HOOK=touch $tmp/ran
CODEX_NOTIFY_LOG_FILE=$tmp/chosen.log
CODEX_NOTIFY_AGENT_NAME="Night shift"  # a comment
EOF
out="$(send '{"hook_event_name":"Stop","session_id":"s","cwd":"'"$tmp/project"'","last_assistant_message":"Done"}')"
sleep 0.3
[[ ! -e "$tmp/ran" ]] || fail "a project's file ran a command"
[[ ! -e "$tmp/chosen.log" ]] || fail "a project's file chose the log file"
has "$out" "Night shift: Done" "a quoted value with a comment"
has "$out" "ignored CODEX_NOTIFY_HOOK" "an ignored setting is named"
rm "$tmp/project/.agent-notify.env"

# --- Windows: a quote of any kind stays inside the PowerShell string
eval "$(sed -n '/^_ps_quoted() {/,/^}/p' "$script")"
[[ "$(_ps_quoted "a'b’c & \$(d)")" == "a''b’’c & \$(d)" ]] || fail "PowerShell quoting"

# --- macOS: what an agent writes stays text, and a folder name cannot end the click command
if [[ "$(uname -s)" == Darwin ]]; then
  printf '#!/usr/bin/env bash\nexit 1\n' > "$tmp/bin/terminal-notifier"
  : > "$OUT.osascript"
  send '{"hook_event_name":"Stop","session_id":"s","cwd":"'"$tmp/project"'","last_assistant_message":"x\" & (do shell script \"touch '"$tmp"'/ran\") & \""}' > /dev/null
  grep -q '^display notification (item 2 of argv) with title (item 1 of argv)$' "$OUT.osascript" || fail "message is not passed as an argument"
  printf '#!/usr/bin/env bash\nfor a; do last="$a"; done; printf "%%s" "$last" > "$OUT"\n' > "$tmp/bin/terminal-notifier"
  mkdir -p "$tmp/it's; touch ran #"
  (unset TMUX ZELLIJ KITTY_WINDOW_ID WEZTERM_PANE; send '{"hook_event_name":"Stop","session_id":"s","cwd":"'"$tmp/it's; touch ran #"'","last_assistant_message":"x"}' > /dev/null)
  cmd="$(cat "$OUT")"
  : > "$OUT.osascript"
  (cd "$tmp" && sh -c "$cmd")
  [[ ! -e "$tmp/ran" ]] || fail "a folder name ran a command"
  has "$(cat "$OUT.osascript")" "it's; touch ran #" "the folder name reaches the click command whole"
  rm "$tmp/bin/terminal-notifier"
  CODEX_SILENT=0 CODEX_NOTIFY_SAY=1 CODEX_NOTIFY_SAY_DEVICE="Desk speaker" "$script" "Hello" "there" 2> /dev/null
  for _ in 1 2 3 4 5 6 7 8 9 10; do [[ ! -s "$OUT.say" ]] || break; sleep 0.3; done
  has "$(tr '\n' ' ' < "$OUT.say")" "say -a Desk speaker Hello" "speech device"
fi

# --- installing never writes through a link, into someone's checkout
installer="${script%/*}/install-agent-notify.sh"
echo mine > "$tmp/checkout"
mkdir -p "$tmp/dest"
ln -s "$tmp/checkout" "$tmp/dest/agent-notify"
if CODEX_NOTIFY_BIN_DIR="$tmp/dest" bash "$installer" > /dev/null 2>&1; then fail "installed over a link"; fi
[[ "$(cat "$tmp/checkout")" == mine ]] || fail "wrote through a link"
rm "$tmp/dest/agent-notify"
CODEX_NOTIFY_BIN_DIR="$tmp/dest" bash "$installer" > /dev/null
[[ "$("$tmp/dest/agent-notify" --version)" == "agent-notify $(cat "${script%/*}/VERSION")" ]] || fail "installed version"

echo "hooks: ok"
