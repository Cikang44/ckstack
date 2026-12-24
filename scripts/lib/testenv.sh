# Shared helpers for oracles that run on Windows (Git Bash) as well as POSIX. Source it; do not run it.
#
#   is_windows              true under Git Bash, MSYS or Cygwin
#   abs_dir <dir>           the directory as a path Bun and Node can open (C:/... on Windows, not /c/... or /tmp)
#   tmpdir                  a new temporary directory, in the same form
#   private_as <path> <oct> exactly that mode on POSIX; on Windows, only the owner, SYSTEM and Administrators
#                           may have access (the ACL rule store-daemon.ts applies to its token files)
#   restrict <path> <oct>   chmod on POSIX; on Windows, the owner-only ACL that private_as checks
#
# Windows has no mode 600 or 700: NTFS files read as 666 and directories as 777, whatever chmod says.

is_windows() { case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) return 0 ;; esac; return 1; }

abs_dir() { # abs_dir <dir>: an absolute path in the form Windows programs open
  if is_windows; then (cd "$1" && pwd -W); else (cd "$1" && pwd); fi
}

tmpdir() { # tmpdir: a new temporary directory, in the form Windows programs open
  local d
  d="$(mktemp -d)"
  if is_windows; then cygpath -m "$d"; else printf '%s\n' "$d"; fi
}

# acl_principals <path>: each principal with an access entry on a Windows path, in the case icacls prints it.
acl_principals() {
  local w out line p
  w="$(cygpath -w "$1")"
  out="$(icacls.exe "$w" 2>/dev/null)" || return 1
  while IFS= read -r line; do
    line="${line%$'\r'}"
    case "$line" in *":("*) ;; *) continue ;; esac
    p="${line%%:(*}"
    p="${p#"$w"}"
    p="$(printf '%s' "$p" | sed 's/^ *//; s/ *$//')"
    [ -n "$p" ] && printf '%s\n' "$p"
  done <<EOF
$out
EOF
}

# owner_only_principal <name>: true for the file's owner, SYSTEM and Administrators (case-insensitive).
owner_only_principal() {
  local p me
  p="$(printf '%s' "$1" | tr 'A-Z' 'a-z')"
  me="$(id -un | tr 'A-Z' 'a-z')"
  case "$p" in
    "nt authority\\system"|"builtin\\administrators"|*"\\$me") return 0 ;;
  esac
  return 1
}

private_as() { # private_as <path> <octal-mode>: true when the path is private to its owner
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

link_dir() { # link_dir <target> <link>: a directory link; a junction on Windows (no admin), a symlink elsewhere
  if is_windows; then
    local wl wt
    wl="$(cygpath -w "$2" | sed "s/'/''/g")"
    wt="$(cygpath -w "$1" | sed "s/'/''/g")"
    powershell.exe -NoProfile -NonInteractive -Command "New-Item -ItemType Junction -Path '$wl' -Target '$wt' | Out-Null"
  else
    ln -s "$1" "$2"
  fi
  [ -L "$2" ] || { echo "link_dir: $2 is not a link after linking to $1" >&2; return 1; }
}

unlink_dir() { # unlink_dir <link>: removes the link only; a junction's contents are not touched
  if is_windows && [ -d "$1" ]; then
    cmd.exe //c rmdir "$(cygpath -w "$1")" >/dev/null
  else
    rm -f "$1"
  fi
}

loosen() { # loosen <path>: open it beyond its owner; chmod 644 on POSIX, a read grant to Everyone on Windows
  if is_windows; then
    MSYS_NO_PATHCONV=1 icacls.exe "$(cygpath -w "$1")" /grant "*S-1-1-0:R" >/dev/null
  else
    chmod 644 "$1"
  fi
}

restrict() { # restrict <path> <octal-mode>
  if is_windows; then
    local w me p rights
    w="$(cygpath -w "$1")"
    me="$(id -un)"
    # Inheritance flags are valid only on a directory: on a file, (OI)(CI) empties the ACL.
    if [ -d "$1" ]; then rights="(OI)(CI)F"; else rights="(F)"; fi
    MSYS_NO_PATHCONV=1 icacls.exe "$w" /inheritance:r /grant:r "$me:$rights" "*S-1-5-18:$rights" "*S-1-5-32-544:$rights" >/dev/null || return 1
    # /inheritance:r keeps explicit grants to others, so remove each of those by name.
    while IFS= read -r p; do
      owner_only_principal "$p" || MSYS_NO_PATHCONV=1 icacls.exe "$w" /remove:g "$p" >/dev/null || return 1
    done < <(acl_principals "$1")
  else
    chmod "$2" "$1"
  fi
}
