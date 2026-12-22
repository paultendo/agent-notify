#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="$repo_root/agent-notify"

tmp_home="$(mktemp -d)"
trap 'rm -rf "$tmp_home"' EXIT

unset CODEX_HOME
mkdir -p "$tmp_home/.codex" "$tmp_home/bin"
export PATH="$tmp_home/bin:$PATH"

# A stand-in for Codex that has hooks, or doesn't
codex_with_hooks() {
  printf '#!/usr/bin/env bash\nprintf "goals  stable  true\\nhooks  stable  %s\\nplugin_hooks  removed  false\\n"\n' "$1" > "$tmp_home/bin/codex"
  chmod +x "$tmp_home/bin/codex"
}

# --- a Codex without hooks: the notify setting
codex_with_hooks false
cat > "$tmp_home/.codex/config.toml" <<'EOF'
model = "gpt-5.4"

[tui]
status_line = ["model"]
EOF

config_file="$tmp_home/.codex/config.toml"

HOME="$tmp_home" "$script" --setup-codex >/dev/null

python3 - "$config_file" "$script" <<'PY'
import pathlib
import sys
import tomllib

config_path = pathlib.Path(sys.argv[1])
script_path = sys.argv[2]
data = tomllib.loads(config_path.read_text())

assert data["notify"] == [script_path], data
assert data["tui"]["status_line"] == ["model"], data
assert "notify" not in data["tui"], data
PY

HOME="$tmp_home" "$script" --setup-codex >/dev/null

notify_count="$(grep -c '^notify = \[' "$config_file")"
if [[ "$notify_count" != "1" ]]; then
  echo "expected one top-level notify entry, found $notify_count" >&2
  exit 1
fi

# A config an older agent-notify broke: its hook was appended under the last table, where Codex never read it
cat > "$config_file" <<'TOML'
model = "gpt-5.4"

[tui]
status_line = ["model"]

notify = ["/old/place/agent-notify"]
TOML

HOME="$tmp_home" "$script" --setup-codex >/dev/null

python3 - "$config_file" "$script" <<'PY'
import pathlib
import sys
import tomllib

data = tomllib.loads(pathlib.Path(sys.argv[1]).read_text())
assert data["notify"] == [sys.argv[2]], data
assert data["tui"] == {"status_line": ["model"]}, data
assert data["model"] == "gpt-5.4", data
PY

# No config yet: the hook is the whole file
rm "$config_file"
HOME="$tmp_home" "$script" --setup-codex >/dev/null
expected="notify = [\"$script\"]"
if [[ "$(cat "$config_file")" != "$expected" ]]; then
  echo "expected a new config holding only the hook, got: $(cat "$config_file")" >&2
  exit 1
fi

# --- a Codex with hooks: hooks.json, with the user's own kept, and our entry in notify still there
codex_with_hooks true
hooks_file="$tmp_home/.codex/hooks.json"
[[ ! -e "$hooks_file" ]] || { echo "hooks written for a Codex without them" >&2; exit 1; }
helper="/x/SkyComputerUseClient.app/Contents/MacOS/SkyComputerUseClient"

check() {
  local before="$1" after="$2"
  printf '%s\n[tui]\nnotify = "mine"\n' "$before" > "$config_file"
  printf '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"mine"}]}]}}' > "$hooks_file"
  HOME="$tmp_home" "$script" --setup-codex >/dev/null
  HOME="$tmp_home" "$script" --setup-codex >/dev/null
  python3 - "$config_file" "$hooks_file" "$after" <<'PY'
import json, pathlib, sys, tomllib

config = tomllib.loads(pathlib.Path(sys.argv[1]).read_text())
assert config.get("notify") == json.loads(sys.argv[3]), config
assert config["tui"] == {"notify": "mine"}, config
hooks = json.loads(pathlib.Path(sys.argv[2]).read_text())["hooks"]
assert hooks["Stop"][0] == {"hooks": [{"type": "command", "command": "mine"}]}, hooks
assert [len(hooks[event]) for event in ("Stop", "PermissionRequest")] == [2, 1], hooks
ours = hooks["Stop"][1]["hooks"][0]
assert "agent-notify" in ours["command"] and "async" not in ours and ours["timeout"] == 10, ours
PY
}
check 'notify = ["/x/agent-notify"]' "[\"$script\"]"
check 'notify = ["/x/other"]' '["/x/other"]'
check 'model = "m"' null
# Computer use keeps the notifier it found inside its own entry
check "notify = [\"$helper\", \"turn-ended\", \"--previous-notify\", \"[\\\"/x/codex-notify\\\"]\"]" "[\"$helper\", \"turn-ended\", \"--previous-notify\", \"[\\\"$script\\\"]\"]"
check "notify = [\"$helper\", \"turn-ended\", \"--previous-notify\", \"[\\\"/x/other\\\"]\"]" "[\"$helper\", \"turn-ended\", \"--previous-notify\", \"[\\\"/x/other\\\"]\"]"

echo "setup-codex: all cases pass"
