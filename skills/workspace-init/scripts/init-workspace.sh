#!/usr/bin/env bash
# Workspace check for the ckstack skills. Read-only by default. --apply makes only the two local edits that are safe to
# repeat: the .gitignore lines and core.hooksPath. It never installs dependencies, links skills, fetches the itsaplan
# contract, creates a store folder, or reads a key. Each of those is printed as a todo line with the command to run.
#
# Usage: init-workspace.sh [--check | --apply] [repo-dir]
# Output: ok, todo, skip, note, added and set lines. Exit 0 when nothing is todo, 1 when something is, and 2 when the
# folder is not inside a git repository or the arguments are wrong.
set -u

mode=check
dir=.
for arg in "$@"; do
  case "$arg" in
    --check) mode=check ;;
    --apply) mode=apply ;;
    -*) echo "usage: init-workspace.sh [--check | --apply] [repo-dir]" >&2; exit 2 ;;
    *) dir="$arg" ;;
  esac
done

top="$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null)" || {
  echo "init-workspace: $dir is not inside a git repository" >&2
  exit 2
}
top="$(cd "$top" && pwd -P)"
cd "$top" || exit 2

todos=0
ok()   { echo "ok:   $1"; }
todo() { echo "todo: $1"; todos=$((todos + 1)); }
skip() { echo "skip: $1"; }
note() { echo "note: $1"; }

# Tools. Missing ones are reported, never installed.
command -v git >/dev/null 2>&1 && ok "git on PATH" || todo "git is not on PATH"
if command -v bun >/dev/null 2>&1; then
  ok "bun $(bun --version 2>/dev/null) on PATH"
else
  todo "bun is not on PATH: the pre-commit gate and the TypeScript tools need it"
fi
if python3 -c "import yaml" >/dev/null 2>&1; then
  ok "python3 with PyYAML"
else
  todo "python3 with PyYAML is missing: the skill checker needs it"
fi

# .gitignore: the two folders that must never be tracked. Lines are appended once; existing lines are kept.
ensure_line() { # ensure_line <pattern> <reason>
  local pattern="$1" reason="$2"
  if [ -f .gitignore ] && grep -qxF -- "$pattern" .gitignore; then
    ok "$pattern is in .gitignore"
    return
  fi
  if [ "$mode" = apply ]; then
    if [ -s .gitignore ] && [ -n "$(tail -c1 .gitignore)" ]; then printf '\n' >> .gitignore; fi
    printf '%s\n' "$pattern" >> .gitignore
    echo "added: $pattern to .gitignore ($reason)"
  else
    todo "add $pattern to .gitignore (run with --apply; $reason)"
  fi
}
ensure_line 'node_modules/' 'dependencies are untracked, and the size gate fails on them'
ensure_line '.ckstack/' 'the files store folder holds session data, not source'

# The pre-commit gate: core.hooksPath points at the repo's hooks, but only where the repo has one.
if [ -f .githooks/pre-commit ]; then
  current="$(git config --get core.hooksPath || true)"
  if [ "$current" = ".githooks" ]; then
    ok "core.hooksPath is .githooks (pre-commit gate on)"
  elif [ "$mode" = apply ]; then
    git config core.hooksPath .githooks
    echo "set: core.hooksPath to .githooks (pre-commit gate on)"
  else
    todo "git config core.hooksPath .githooks (run with --apply; turns on the pre-commit gate)"
  fi
else
  skip "no .githooks/pre-commit in this repo"
fi

# Dependencies: reported with the command. The frozen lock is the only install that is repeatable.
if [ -f package.json ]; then
  if [ -d node_modules ]; then
    ok "node_modules present"
  else
    todo "install dependencies: bun install --frozen-lockfile"
  fi
else
  skip "no package.json, so no dependencies to install"
fi

# Skill links: install.sh links each skill into the agent roots. Reported with the command; it writes under $HOME.
claude_root="${CLAUDE_ROOT:-$HOME/.claude}"
if [ -x scripts/install.sh ] && [ -d skills ]; then
  total=0
  unlinked=0
  elsewhere=""
  for d in skills/*/; do
    [ -d "$d" ] || continue
    name="$(basename "$d")"
    total=$((total + 1))
    link="$claude_root/skills/$name"
    if [ ! -L "$link" ] || [ ! -e "$link" ]; then
      unlinked=$((unlinked + 1))
    elif [ "$(readlink "$link")" != "$top/skills/$name" ]; then
      elsewhere="$(readlink "$link")"
    fi
  done
  if [ "$unlinked" -eq 0 ]; then
    ok "all $total skills linked into $claude_root/skills"
    [ -z "$elsewhere" ] || note "the links point at another checkout ($(dirname "$elsewhere")), not at this one"
  else
    todo "$unlinked of $total skills are not linked: run ./scripts/install.sh (writes under ~/.agents and ~/.claude)"
  fi
else
  skip "no scripts/install.sh or skills/ here"
fi

# The itsaplan contract: its sha256 must match the lock. The owner fetches it; this only compares.
contract="${ITSAPLAN_CONTRACT:-$HOME/.local/share/ckstack/itsaplan/openapi-1.15.0.json}"
lock="skills/store-contract/itsaplan/openapi.lock.json"
if [ ! -f "$contract" ]; then
  todo "itsaplan contract missing at $contract: the pre-commit gate needs it. The owner fetches it; scripts/fetch-itsaplan-openapi.js refuses to"
elif [ ! -f "$lock" ]; then
  note "no $lock here, so the contract's sha256 is not compared"
else
  expected="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1])).get("sha256", ""))' "$lock" 2>/dev/null)"
  actual="$(sha256sum "$contract" | cut -d' ' -f1)"
  if [ -n "$expected" ] && [ "$expected" = "$actual" ]; then
    ok "itsaplan contract matches openapi.lock.json"
  else
    todo "itsaplan contract does not match openapi.lock.json (expected ${expected:-none}, found $actual)"
  fi
fi

# The store daemon: its home, token, config and listener. A token and a key file are checked by mode and presence, never
# opened. config.json is read for the port and the project key-file paths only. --apply makes the home and the token and
# config modes right; it never writes a key, never changes a key file's mode, and never starts the daemon.
# Private modes. On POSIX these are chmod and stat. Windows has no mode 600 or 700, so there the rule is the ACL, as in
# the store daemon: only the owner, SYSTEM and Administrators may have access. Same helpers as scripts/lib/testenv.sh.
is_windows() { case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) return 0 ;; esac; return 1; }
acl_principals() { # the SID, or SDDL alias, of each allow entry on a Windows path. Names are never read: Windows translates them.
  local w t
  w="$(cygpath -w "$1")"
  t="$(mktemp)" || return 1
  MSYS_NO_PATHCONV=1 icacls.exe "$w" /save "$(cygpath -w "$t")" /q >/dev/null 2>&1 || { rm -f "$t"; return 1; }
  # The saved descriptor is UTF-16; its D: line holds one (type;flags;rights;;;sid) group per entry.
  tr -d '\000\377\376\r' < "$t" | grep '^D:' | grep -o '([^)]*)' | awk -F';' '$1 !~ /^\((D|OD|XD)$/ { sub(/\)$/, "", $6); print $6 }'
  rm -f "$t"
}
current_sid() { # the security ID of the current user
  MSYS_NO_PATHCONV=1 "$(cygpath -u "${SYSTEMROOT:-C:\\Windows}")/System32/whoami.exe" /user /fo csv /nh | grep -o 'S-1-[0-9-]*' | head -n 1
}
owner_only_principal() { # true for the SID or alias of the current user, SYSTEM or Administrators
  local me
  case "$1" in SY|BA|S-1-5-18|S-1-5-32-544) return 0 ;; esac
  me="$(current_sid)"
  [ -n "$me" ] || return 1
  [ "$1" = "$me" ] && return 0
  # SDDL writes the machine's built-in Administrator account (relative ID 500) as LA.
  [ "$1" = LA ] && case "$me" in *-500) return 0 ;; esac
  return 1
}
private_as() { # private_as <path> <octal>: exactly that mode on POSIX; owner-only ACL on Windows
  if is_windows; then
    local p n=0
    while IFS= read -r p; do
      owner_only_principal "$p" || return 1
      n=$((n + 1))
    done < <(acl_principals "$1")
    [ "$n" -gt 0 ]   # an empty ACL shuts out the owner too, so it is not private
    return
  fi
  [ "$(stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1")" = "$2" ]
}
restrict() { # restrict <path> <octal>: chmod on POSIX; on Windows, owner, SYSTEM and Administrators only
  if is_windows; then
    local w me rights
    w="$(cygpath -w "$1")"
    me="$(current_sid)"
    [ -n "$me" ] || return 1
    # Inheritance flags are valid only on a directory: on a file, (OI)(CI) empties the ACL.
    if [ -d "$1" ]; then rights="(OI)(CI)F"; else rights="(F)"; fi
    # /reset drops every explicit grant, then /inheritance:r drops the inherited ones, leaving only these three.
    MSYS_NO_PATHCONV=1 icacls.exe "$w" /reset >/dev/null || return 1
    MSYS_NO_PATHCONV=1 icacls.exe "$w" /inheritance:r /grant:r "*$me:$rights" "*S-1-5-18:$rights" "*S-1-5-32-544:$rights" >/dev/null || return 1
  else
    chmod "$2" "$1"
  fi
}
daemon_home="${CKSTACK_DAEMON_HOME:-$HOME/.ckstack/store-daemon}"
if [ -d "$daemon_home" ]; then
  if private_as "$daemon_home" 700; then
    ok "daemon home $daemon_home (private to its owner)"
  elif [ "$mode" = apply ]; then
    restrict "$daemon_home" 700
    echo "set: daemon home $daemon_home private to its owner"
  else
    todo "daemon home $daemon_home is not private to its owner: chmod 700 $daemon_home, or on Windows an owner-only ACL (run with --apply)"
  fi
elif [ "$mode" = apply ]; then
  mkdir -p "$daemon_home" && restrict "$daemon_home" 700
  echo "created: daemon home $daemon_home (private to its owner)"
else
  todo "create the daemon home: mkdir -m 700 $daemon_home, private to its owner (run with --apply)"
fi

token="$daemon_home/token"
if [ -f "$token" ]; then
  if private_as "$token" 600; then
    ok "daemon token present (private to its owner; not read)"
  elif [ "$mode" = apply ]; then
    restrict "$token" 600
    echo "set: daemon token private to its owner"
  else
    todo "daemon token is not private to its owner: chmod 600 $token, or on Windows an owner-only ACL (run with --apply)"
  fi
else
  note "no daemon token yet: the daemon creates it, private to its owner, on its first start"
fi

config="$daemon_home/config.json"
if [ ! -f "$config" ]; then
  todo "daemon config missing at $config: write the port (47964) and each project's base and keyFile, see skills/store-contract/itsaplan/README.md"
else
  if ! private_as "$config" 600; then
    if [ "$mode" = apply ]; then
      restrict "$config" 600
      echo "set: daemon config private to its owner"
    else
      todo "daemon config is not private to its owner: chmod 600 $config, or on Windows an owner-only ACL (run with --apply)"
    fi
  fi
  report="$(python3 - "$config" <<'PY'
import json, os, stat, sys
try:
    with open(sys.argv[1]) as fh:
        c = json.load(fh)
except (OSError, ValueError):
    print("invalid")
    sys.exit(0)
print("port", c.get("port", 47964))
for name, p in sorted((c.get("projects") or {}).items()):
    kf = (p or {}).get("keyFile") or ""
    if not os.path.isfile(kf):
        print("project", name, "key-missing", "-", kf or "-")
    else:
        print("project", name, "key-present", "-", kf)  # its mode is checked in bash, where Windows ACLs are read
PY
)"
  report="${report//$'\r'/}"   # Python on Windows prints CRLF; a \r would break the port and path fields
  if [ "$report" = invalid ]; then
    todo "daemon config is not valid JSON: $config"
  else
    port=47964
    while read -r kind name status mode_or_path path; do
      case "$kind" in
        port) port="$name" ;;
        project)
          case "$status" in
            key-missing)
              todo "project $name: key file missing at $path; the daemon reads each key at start, so it cannot start for $name. The owner restores it. This skill never opens it" ;;
            key-present)
              if private_as "$path" 600; then
                ok "project $name key file present (private to its owner; not read)"
              else
                todo "project $name key file is not private to its owner: chmod 600 $path, or on Windows an owner-only ACL (the owner's file; this skill does not change key files)"
              fi ;;
          esac ;;
      esac
    done <<< "$report"
    case "$port" in
      ''|*[!0-9]*) todo "daemon config has no usable port: $port" ;;
      *)
        if (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null; then
          ok "daemon listening on 127.0.0.1:$port"
        else
          todo "daemon not listening on 127.0.0.1:$port: start it with bun skills/store-contract/scripts/store-daemon.ts, or enable its systemd user unit (see that file's header)"
        fi ;;
    esac
  fi
fi
note "the systemd user unit is installed by hand (skills/store-contract/scripts/store-daemon.service); this check does not look for it"

# The store is chosen with store-select, never here. A files store folder is created only by an explicit init.
if [ -d .ckstack ]; then
  ok ".ckstack/ store folder present"
else
  note "no .ckstack/ folder. Choose the store with store-select; a files store is created only by: bun skills/store-contract/scripts/study-store.ts --init .ckstack"
fi

# The repo's own skill checks, read-only.
for check in scripts/check-skills.py scripts/check-skill-paths.py; do
  [ -f "$check" ] || continue
  if out="$(python3 "$check" 2>&1)"; then
    ok "$check passes"
  else
    todo "$check fails: $(printf '%s' "$out" | tail -n 1)"
  fi
done

echo "workspace: $top (mode: $mode, todo: $todos)"
[ "$todos" -eq 0 ] && exit 0
exit 1
