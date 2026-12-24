#!/usr/bin/env bash
# Oracle for the workspace-init skill: scripts/init-workspace.sh checks a git workspace, and --apply makes only the two
# local edits that are safe to repeat (the .gitignore lines and core.hooksPath). Checks: a folder outside git is refused;
# --check changes nothing; --apply adds each line once and is repeatable; an existing .gitignore keeps its lines; the hooks
# path is set only when the repo has a pre-commit hook; a missing contract is reported; a contract whose sha256 matches the
# lock is reported as ok.
set -u
here="$(cd "$(dirname "$0")" && pwd -W 2>/dev/null || pwd)"
. "$here/../../../scripts/lib/testenv.sh"
script="$here/init-workspace.sh"
tmp="$(tmpdir)"
trap 'rm -rf "$tmp"' EXIT
# Every run uses a temporary daemon home, never the owner's real one.
export CKSTACK_DAEMON_HOME="$tmp/daemon-default"
fails=0
expect() { if "${@:2}"; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails + 1)); fi; }

# A fresh repo with a pre-commit hook. The contract path points at nothing, so the contract check reports it.
new_repo() {
  local d="$1"
  mkdir -p "$d/.githooks"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$d/.githooks/pre-commit"
  chmod +x "$d/.githooks/pre-commit"
  git -C "$d" init -q
}

# 1. A folder outside git is refused.
mkdir -p "$tmp/plain"
ITSAPLAN_CONTRACT="$tmp/none.json" bash "$script" --check "$tmp/plain" > "$tmp/plain.out" 2>&1
plain_rc=$?
refused() { [ "$plain_rc" -eq 2 ] && grep -q "not inside a git repository" "$tmp/plain.out"; }
expect "a folder outside git is refused (exit 2)" refused

# 2. --check reports the missing lines and the hooks path, exits 1, and changes nothing.
r="$tmp/repo"; new_repo "$r"
ITSAPLAN_CONTRACT="$tmp/none.json" bash "$script" --check "$r" > "$tmp/check.out" 2>&1
check_rc=$?
check_reports() { [ "$check_rc" -eq 1 ] && grep -q "todo: add node_modules/ to .gitignore" "$tmp/check.out" \
  && grep -q "todo: git config core.hooksPath .githooks" "$tmp/check.out"; }
expect "--check reports missing setup and exits 1" check_reports
check_leaves_gitignore() { [ ! -e "$r/.gitignore" ]; }
expect "--check does not create .gitignore" check_leaves_gitignore
check_leaves_hooks() { [ -z "$(git -C "$r" config --get core.hooksPath || true)" ]; }
expect "--check does not set core.hooksPath" check_leaves_hooks

# 3. --apply adds each line once and sets the hooks path.
ITSAPLAN_CONTRACT="$tmp/none.json" bash "$script" --apply "$r" > "$tmp/apply1.out" 2>&1
apply_adds() { grep -qx 'node_modules/' "$r/.gitignore" && grep -qx '.ckstack/' "$r/.gitignore" \
  && [ "$(git -C "$r" config --get core.hooksPath)" = ".githooks" ]; }
expect "--apply adds the .gitignore lines and sets core.hooksPath" apply_adds

# 4. A second --apply adds nothing.
ITSAPLAN_CONTRACT="$tmp/none.json" bash "$script" --apply "$r" > "$tmp/apply2.out" 2>&1
repeat_adds_nothing() { [ "$(grep -cx 'node_modules/' "$r/.gitignore")" -eq 1 ] && [ "$(grep -cx '.ckstack/' "$r/.gitignore")" -eq 1 ] \
  && ! grep -q "^added:" "$tmp/apply2.out"; }
expect "a second --apply adds nothing (each line once)" repeat_adds_nothing

# 5. An existing .gitignore keeps its lines, and a missing final newline is added before the new line.
r2="$tmp/repo2"; new_repo "$r2"
printf 'dist' > "$r2/.gitignore"
ITSAPLAN_CONTRACT="$tmp/none.json" bash "$script" --apply "$r2" > "$tmp/apply3.out" 2>&1
keeps_lines() { grep -qx 'dist' "$r2/.gitignore" && grep -qx 'node_modules/' "$r2/.gitignore" && grep -qx '.ckstack/' "$r2/.gitignore"; }
expect "an existing .gitignore keeps its lines and gains the new ones on their own lines" keeps_lines

# 6. No pre-commit hook: --apply does not set the hooks path.
r3="$tmp/repo3"; mkdir -p "$r3"; git -C "$r3" init -q
ITSAPLAN_CONTRACT="$tmp/none.json" bash "$script" --apply "$r3" > "$tmp/apply4.out" 2>&1
no_hook_no_path() { [ -z "$(git -C "$r3" config --get core.hooksPath || true)" ] && grep -q "skip: no .githooks/pre-commit" "$tmp/apply4.out"; }
expect "without a pre-commit hook, --apply leaves core.hooksPath unset" no_hook_no_path

# 7. A missing contract is reported, and a contract that matches the lock is ok.
missing_reported() { grep -q "todo: itsaplan contract missing at $tmp/none.json" "$tmp/check.out"; }
expect "a missing itsaplan contract is reported" missing_reported
r4="$tmp/repo4"; new_repo "$r4"
mkdir -p "$r4/skills/store-contract/itsaplan"
printf 'contract body\n' > "$tmp/contract.json"
sha="$(sha256sum "$tmp/contract.json" | cut -d' ' -f1)"
printf '{"version":"test","sha256":"%s"}\n' "$sha" > "$r4/skills/store-contract/itsaplan/openapi.lock.json"
ITSAPLAN_CONTRACT="$tmp/contract.json" bash "$script" --check "$r4" > "$tmp/contract.out" 2>&1
contract_ok() { grep -q "ok:   itsaplan contract matches openapi.lock.json" "$tmp/contract.out"; }
expect "a contract whose sha256 matches the lock is ok" contract_ok
printf 'changed\n' > "$tmp/contract.json"
ITSAPLAN_CONTRACT="$tmp/contract.json" bash "$script" --check "$r4" > "$tmp/contract2.out" 2>&1
contract_mismatch() { grep -q "todo: itsaplan contract does not match openapi.lock.json" "$tmp/contract2.out"; }
expect "a contract whose sha256 differs from the lock is reported" contract_mismatch

# 8. The daemon home: --check reports a missing home and creates nothing; --apply creates it with mode 700.
dh="$tmp/daemon-a"
export CKSTACK_DAEMON_HOME="$dh"
r5="$tmp/repo5"; new_repo "$r5"
ITSAPLAN_CONTRACT="$tmp/none.json" bash "$script" --check "$r5" > "$tmp/d1.out" 2>&1
home_todo_no_create() { grep -q "todo: create the daemon home: mkdir -m 700 $dh" "$tmp/d1.out" && [ ! -e "$dh" ]; }
expect "--check reports a missing daemon home and creates nothing" home_todo_no_create
ITSAPLAN_CONTRACT="$tmp/none.json" bash "$script" --apply "$r5" > "$tmp/d2.out" 2>&1
home_created() { private_as "$dh" 700 && grep -q "created: daemon home $dh" "$tmp/d2.out"; }
expect "--apply creates the daemon home private to its owner (mode 700 on POSIX)" home_created

# 9. A token that is too open is made private to its owner, and its value reaches no output.
tok_value="token-$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')"
printf '%s\n' "$tok_value" > "$dh/token"
loosen "$dh/token"
ITSAPLAN_CONTRACT="$tmp/none.json" bash "$script" --apply "$r5" > "$tmp/d3.out" 2>&1
token_fixed() { private_as "$dh/token" 600 && grep -q "set: daemon token private to its owner" "$tmp/d3.out"; }
expect "--apply makes the daemon token private to its owner" token_fixed
token_hidden() { ! grep -qF -- "$tok_value" "$tmp/d1.out" "$tmp/d2.out" "$tmp/d3.out"; }
expect "the token value reaches no output" token_hidden

# 10. No config, then an invalid config.
ITSAPLAN_CONTRACT="$tmp/none.json" bash "$script" --check "$r5" > "$tmp/d4.out" 2>&1
config_missing_reported() { grep -q "todo: daemon config missing at $dh/config.json" "$tmp/d4.out"; }
expect "a missing daemon config is reported" config_missing_reported
printf '{not json' > "$dh/config.json"
restrict "$dh/config.json" 600
ITSAPLAN_CONTRACT="$tmp/none.json" bash "$script" --check "$r5" > "$tmp/d5.out" 2>&1
invalid_config_reported() { grep -q "todo: daemon config is not valid JSON" "$tmp/d5.out"; }
expect "an invalid daemon config is reported" invalid_config_reported

# 11. A valid config with a project key file. The key file is checked by mode and never opened: its content reaches no output.
port="$(python3 -c "import socket; s = socket.socket(); s.bind(('127.0.0.1', 0)); print(s.getsockname()[1]); s.close()")"
mkdir -p "$tmp/keys"
kf="$tmp/keys/apipe.key"
secret="sentinel-$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')"
printf '%s\n' "$secret" > "$kf"
restrict "$kf" 600
python3 -c 'import json, sys; json.dump({"port": int(sys.argv[1]), "leadTaskLimit": 4, "projects": {"APIPE": {"base": "https://example.invalid", "keyFile": sys.argv[2]}}}, open(sys.argv[3], "w"))' "$port" "$kf" "$dh/config.json"
restrict "$dh/config.json" 600
ITSAPLAN_CONTRACT="$tmp/none.json" bash "$script" --check "$r5" > "$tmp/d6.out" 2>&1
key_ok_not_printed() { grep -q "ok:   project APIPE key file present (private to its owner; not read)" "$tmp/d6.out"; }
expect "a project key file at mode 600 is present" key_ok_not_printed
not_listening() { grep -q "todo: daemon not listening on 127.0.0.1:$port" "$tmp/d6.out"; }
expect "a daemon that is not listening is reported" not_listening

# 12. A process listening on the configured port is reported as listening.
python3 -c 'import socket, sys, time; s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1", int(sys.argv[1]))); s.listen(); time.sleep(20)' "$port" &
listener=$!
sleep 1
ITSAPLAN_CONTRACT="$tmp/none.json" bash "$script" --check "$r5" > "$tmp/d7.out" 2>&1
kill "$listener" 2>/dev/null
wait "$listener" 2>/dev/null
listening() { grep -q "ok:   daemon listening on 127.0.0.1:$port" "$tmp/d7.out"; }
expect "a daemon listening on its port is ok" listening

# 13. A key file open to others is reported, and --apply leaves its mode alone.
loosen "$kf"
ITSAPLAN_CONTRACT="$tmp/none.json" bash "$script" --apply "$r5" > "$tmp/d8.out" 2>&1
key_mode_untouched() { ! private_as "$kf" 600 && grep -q "todo: project APIPE key file is not private to its owner" "$tmp/d8.out"; }
expect "--apply leaves a key file's mode alone and reports it" key_mode_untouched

# 14. A key file that is missing is reported.
rm -f "$kf"
ITSAPLAN_CONTRACT="$tmp/none.json" bash "$script" --check "$r5" > "$tmp/d9.out" 2>&1
key_missing_reported() { grep -q "todo: project APIPE: key file missing at $kf" "$tmp/d9.out"; }
expect "a missing key file is reported" key_missing_reported
key_content_hidden() { ! grep -qF -- "$secret" "$tmp"/d*.out; }
expect "the key file's content reaches no output in any run" key_content_hidden

# 15. Skill links: a missing link is a todo; a link into this workspace is ok; a link into another checkout is ok, with a note.
lr="$tmp/linkrepo"; new_repo "$lr"; mkdir -p "$lr/scripts" "$lr/skills/alpha" "$lr/skills/beta"
printf '#!/usr/bin/env bash\n' > "$lr/scripts/install.sh"; chmod +x "$lr/scripts/install.sh"
touch "$lr/skills/alpha/SKILL.md" "$lr/skills/beta/SKILL.md"
export CLAUDE_ROOT="$tmp/claude"; mkdir -p "$CLAUDE_ROOT/skills"
ITSAPLAN_CONTRACT="$tmp/none.json" bash "$script" --check "$lr" > "$tmp/l1.out" 2>&1
links_missing_todo() { grep -q "todo: 2 of 2 skills are not linked" "$tmp/l1.out"; }
expect "missing skill links are a todo" links_missing_todo
link_dir "$lr/skills/alpha" "$CLAUDE_ROOT/skills/alpha"
link_dir "$lr/skills/beta" "$CLAUDE_ROOT/skills/beta"
ITSAPLAN_CONTRACT="$tmp/none.json" bash "$script" --check "$lr" > "$tmp/l2.out" 2>&1
links_here_ok() { grep -q "ok:   all 2 skills linked into $CLAUDE_ROOT/skills" "$tmp/l2.out" && ! grep -q "note: the links point at another checkout" "$tmp/l2.out"; }
expect "skill links into this workspace are ok" links_here_ok
mkdir -p "$tmp/other/skills/alpha" "$tmp/other/skills/beta"
touch "$tmp/other/skills/alpha/SKILL.md" "$tmp/other/skills/beta/SKILL.md"
unlink_dir "$CLAUDE_ROOT/skills/alpha"; unlink_dir "$CLAUDE_ROOT/skills/beta"
link_dir "$tmp/other/skills/alpha" "$CLAUDE_ROOT/skills/alpha"
link_dir "$tmp/other/skills/beta" "$CLAUDE_ROOT/skills/beta"
ITSAPLAN_CONTRACT="$tmp/none.json" bash "$script" --check "$lr" > "$tmp/l3.out" 2>&1
links_elsewhere_noted() { grep -q "ok:   all 2 skills linked" "$tmp/l3.out" && grep -q "note: the links point at another checkout" "$tmp/l3.out"; }
expect "links into another checkout are ok, with a note" links_elsewhere_noted
unset CLAUDE_ROOT

if [ "$fails" -eq 0 ]; then echo "workspace-init oracle: green"; exit 0; fi
echo "workspace-init oracle: $fails check(s) failed"
exit 1
