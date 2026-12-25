#!/usr/bin/env bash
# Oracle: the owner-only rule is decided by security ID, never by an account or group name, which Windows
# translates. The descriptor checks run everywhere; the helper checks need a Windows ACL.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../../.." && pwd)"
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }

mod="$here/acl.ts"
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) windows=1; mod="$(cygpath -m "$mod")" ;; *) windows=0 ;; esac
ACL_MODULE="$mod" bun -e '
const { sddlBreach } = require(process.env.ACL_MODULE);
const me = "S-1-5-21-1-2-3-1001";
const base = `(A;;FA;;;SY)(A;;FA;;;BA)(A;;FA;;;${me})`;
let failed = 0;
function check(name, sddl, who, want) {
  let got;
  try { got = sddlBreach(sddl, who); } catch { got = "throws"; }
  if (got === want) console.log("ok   " + name);
  else { failed++; console.log(`FAIL ${name}: got ${got}, want ${want}`); }
}
check("owner, SYSTEM and Administrators are private", "f\r\nD:PAI" + base + "\r\n", me, null);
check("Everyone is a breach", "D:" + base + "(A;;FR;;;WD)", me, "Everyone (WD)");
check("Users is a breach", "D:" + base + "(A;ID;FR;;;BU)", me, "Users (BU)");
check("another account is a breach", "D:" + base + "(A;;FR;;;S-1-5-21-1-2-3-1002)", me, "S-1-5-21-1-2-3-1002");
check("a conditional allow entry is checked", "D:" + base + "(XA;;FR;;;WD;(Member_of {SID(BA)}))", me, "Everyone (WD)");
check("a deny entry grants nothing", "D:(D;;FA;;;WD)" + base, me, null);
check("LA is the owner when the owner is account 500", "D:(A;;FA;;;LA)", "S-1-5-21-1-2-3-500", null);
check("LA is a breach for any other owner", "D:(A;;FA;;;LA)", me, "LA");
check("an empty DACL cannot be checked", "D:PAI", me, "throws");
check("a missing DACL cannot be checked", "D:NO_ACCESS_CONTROL", me, "throws");
process.exit(failed ? 1 : 0);
' || fails=$((fails + 1))

if [ "$windows" = 1 ]; then
  . "$root/scripts/lib/testenv.sh"
  tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
  echo x > "$tmp/f"
  me="$(current_sid)"
  case "$me" in S-1-*) ok "the current user's SID is read" ;; *) bad "the current user's SID is read (got '$me')" ;; esac
  restrict "$tmp/f" 600 && private_as "$tmp/f" 600 && ok "restrict makes a file private" || bad "restrict makes a file private"
  MSYS_NO_PATHCONV=1 icacls.exe "$(cygpath -w "$tmp/f")" /grant "*S-1-1-0:R" >/dev/null
  private_as "$tmp/f" 600 && bad "a grant to Everyone is not private" || ok "a grant to Everyone is not private"
  restrict "$tmp/f" 600 && private_as "$tmp/f" 600 && ok "restrict removes the extra grant" || bad "restrict removes the extra grant"
  # A localized machine prints other names; only the SID form may decide.
  owner_only_principal BA && owner_only_principal SY && ok "SYSTEM and Administrators are allowed by SID" || bad "SYSTEM and Administrators are allowed by SID"
else
  echo "SKIP the helper checks (they need a Windows ACL)"
fi

if [ "$fails" = 0 ]; then echo "test-acl-sid: all checks passed"; else echo "test-acl-sid: $fails FAILED"; exit 1; fi
