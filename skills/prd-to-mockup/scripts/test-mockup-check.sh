#!/usr/bin/env bash
# Oracle for prd-to-mockup (APIPE-399): the check passes a correct mockup and fails each seeded defect.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
chain="$here/../../prd-pipeline/scripts/chain.py"
check="$here/mockup_check.py"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fail=0

spec() { # spec <dir>: a locked-shape spec with two UI requirements and one non-UI requirement
  cat > "$1/spec.md" <<'EOF'
# Spec

## Requirements

- **FR-001** The user signs in with an email and password.
  - check: `npm test -- login.submit`
  - screen: login
  - Scenario: sign in
    - Given a registered user
    - When they submit valid credentials
    - Then they see the dashboard

- **FR-002** The user sees their open orders.
  - check: `npm test -- orders.list`
  - screen: orders
  - Scenario: list orders
    - Given a signed-in user with two orders
    - When they open the orders screen
    - Then both orders are listed

- **FR-003** The service writes an audit record for each sign-in.
  - check: `npm test -- audit.signin`
  - Scenario: audit
    - Given a sign-in
    - When it succeeds
    - Then an audit record exists

## Non-functional requirements

Not applicable for this fixture.
EOF
}

mockup() { # mockup <dir>: a correct mockup for the locked spec in <dir>
  mkdir -p "$1/mockup"
  sha=$(sha256sum "$1/spec.lock" | cut -d' ' -f1)
  printf '{"spec_lock_sha256": "%s", "screens": {"FR-001": "login", "FR-002": "orders"}}\n' "$sha" > "$1/mockup/screens.json"
  cat > "$1/mockup/index.html" <<'EOF'
<!doctype html><html><body>
<nav><a href="#FR-001">login</a> <a href="#FR-002">orders</a></nav>
<section id="FR-001"><h2>FR-001 login</h2><form><input name="email"><input type="password" name="password"><button>Sign in</button></form></section>
<section id="FR-002"><h2>FR-002 orders</h2><ul><li>Order 1</li><li>Order 2</li></ul></section>
</body></html>
EOF
  printf -- '- FR-001: ok\n- FR-002: ok\n' > "$1/mockup/review.md"
}

expect() { # expect <name> <want-exit> <dir>
  out=$(python3 "$check" "$3" 2>&1); rc=$?
  if [ "$rc" -eq "$2" ]; then
    echo "ok   $1 (exit $rc)"
  else
    echo "FAIL $1: want exit $2, got $rc"
    echo "$out" | sed 's/^/     /'
    fail=1
  fi
}

# 1. A correct mockup of a locked spec passes.
d="$tmp/good"; mkdir -p "$d"; spec "$d"
python3 "$chain" lock "$d" >/dev/null || { echo "FAIL setup: spec does not lock"; exit 1; }
mockup "$d"
expect "correct mockup passes" 0 "$d"

# 2. A section with no screen entry (unmapped) fails.
d="$tmp/unmapped"; mkdir -p "$d"; spec "$d"; python3 "$chain" lock "$d" >/dev/null; mockup "$d"
printf '<section id="FR-009"><h2>extra</h2></section>\n' >> "$d/mockup/index.html"
expect "unmapped section fails" 1 "$d"

# 3. A reference to an external host fails: the mockup must work offline.
d="$tmp/external"; mkdir -p "$d"; spec "$d"; python3 "$chain" lock "$d" >/dev/null; mockup "$d"
printf '<script src="https://cdn.example.com/x.js"></script>\n' >> "$d/mockup/index.html"
expect "external reference fails" 1 "$d"

# 4. A spec changed after the mockup was built makes the mockup stale.
d="$tmp/stale"; mkdir -p "$d"; spec "$d"; python3 "$chain" lock "$d" >/dev/null; mockup "$d"
sed -i 's/The user signs in with an email and password./The user signs in with a passkey./' "$d/spec.md"
python3 "$chain" lock "$d" --accept-change >/dev/null
expect "stale mockup fails" 1 "$d"

# 5. A screen with no review decision fails.
d="$tmp/unreviewed"; mkdir -p "$d"; spec "$d"; python3 "$chain" lock "$d" >/dev/null; mockup "$d"
printf -- '- FR-001: ok\n' > "$d/mockup/review.md"
expect "missing review decision fails" 1 "$d"

# 6. A UI requirement with no screen in screens.json fails (incomplete mapping).
d="$tmp/partial"; mkdir -p "$d"; spec "$d"; python3 "$chain" lock "$d" >/dev/null; mockup "$d"
sha=$(sha256sum "$d/spec.lock" | cut -d' ' -f1)
printf '{"spec_lock_sha256": "%s", "screens": {"FR-001": "login"}}\n' "$sha" > "$d/mockup/screens.json"
expect "unmapped UI requirement fails" 1 "$d"

# 7. A feature with no UI requirements skips the step and passes.
d="$tmp/no-ui"; mkdir -p "$d"; spec "$d"; sed -i '/screen:/d' "$d/spec.md"
expect "no UI requirements skips" 0 "$d"

if [ "$fail" -eq 0 ]; then echo "all mockup-check cases pass"; else echo "mockup-check cases FAILED"; fi
exit "$fail"
