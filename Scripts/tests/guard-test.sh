#!/bin/bash
# Tests for Scripts/guard.sh. Builds throwaway git repositories, never touches the real .local/.
# Every test secret is assembled at run time from pieces, so this file passes the guard itself.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
GUARD_SRC="$HERE/../guard.sh"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
unset CI

PASS=0
FAIL=0
N=0

# Secrets built from pieces (never written as one literal in this file).
D5='-----'
PEM_LINE="${D5}BEGIN ""PRIVATE KEY${D5}"
JSON_VALUE="$(printf 'xy%.0s' 1 2 3 4)"
JSON_KEY="{\"private""_key\": \"$JSON_VALUE\"}"
STRIPE_LIKE="s""k_$(printf 'Ab1%.0s' 1 2 3 4 5 6 7)" # low-entropy body, 21 characters
SERVICE_TYPE='{"type": "service''_account"}'
DENY_WORD="Zq9fixturename"

new_repo() {
    N=$((N + 1))
    R="$ROOT/r$N"
    mkdir -p "$R/Scripts" "$R/.local"
    cp "$GUARD_SRC" "$R/Scripts/guard.sh" 2>/dev/null
    (
        cd "$R" || exit 1
        git init -q .
        git config user.name "Test User"
        git config user.email "test@example.invalid"
        printf '%s\n' "$DENY_WORD" "# comment" "" > .local/denylist.txt
    )
}

run_guard() { # args...; sets OUT and RC. Runs in $R with a clean environment
    OUT="$(cd "$R" && env -u CI LC_ALL=C /bin/bash Scripts/guard.sh "$@" 2>&1)"
    RC=$?
}

check() { # description expected-rc [grep pattern expected in OUT] [-n pattern NOT expected]
    local desc="$1" want="$2" pat="${3:-}" nopat="${4:-}"
    local ok=1
    [ "$RC" = "$want" ] || ok=0
    if [ -n "$pat" ] && ! printf '%s\n' "$OUT" | grep -q -E -e "$pat"; then ok=0; fi
    if [ -n "$nopat" ] && printf '%s\n' "$OUT" | grep -q -F -e "$nopat"; then ok=0; fi
    if [ $ok = 1 ]; then
        PASS=$((PASS + 1))
        echo "ok   $desc"
    else
        FAIL=$((FAIL + 1))
        echo "FAIL $desc (rc=$RC want=$want)"
        printf '%s\n' "$OUT" | sed 's/^/     | /'
    fi
}

stage() { # file content
    (
        cd "$R" || exit 1
        mkdir -p "$(dirname "$1")"
        printf '%s\n' "$2" > "$1"
        git add -f -- "$1"
    )
}

# 1. guard.sh exists at all
if [ ! -f "$GUARD_SRC" ]; then
    echo "FAIL guard.sh not found at $GUARD_SRC"
    exit 1
fi

new_repo; stage ok.txt "hello world"
run_guard --staged; check "clean staged file passes" 0

new_repo; stage notes.txt "line one
$PEM_LINE"
run_guard --staged; check "PEM marker fails, reported as file:line: rule" 1 '^notes\.txt:2: '
check "PEM output never shows the secret" 1 '' "PRIVATE KEY"

new_repo; stage notes.json "$JSON_KEY"
run_guard --staged; check "json private key with value fails" 1 '^notes\.json:1: '
check "json output hides value" 1 '' "$JSON_VALUE"

new_repo; stage k.txt "token = $STRIPE_LIKE"
run_guard --staged; check "sk_ plus 20 alphanumerics fails" 1 '^k\.txt:1: '
check "sk_ output hides value" 1 '' "$STRIPE_LIKE"

new_repo; stage sa.txt "$SERVICE_TYPE"
run_guard --staged; check "service account marker fails" 1 '^sa\.txt:1: '

new_repo; stage ok.swift "let task_manager_helper_function_name_long = 1"
run_guard --staged; check "task_ identifier is not a false positive" 0

for f in "AuthKey_ABC123.p8" "play-service-account.json" "Local.xcconfig" "Config/Local.xcconfig" \
    ".local/notes.md" "sub/dir/key.pem" "My Keys/AuthKey_ZZZ999.p8" "GoogleService-Info.plist" "denylist.txt"; do
    new_repo; stage "$f" "harmless"
    run_guard --staged; check "forbidden path fails even when force-added: $f" 1 'forbidden-path'
done

new_repo; stage "AuthKey_KEYID9999.p8" "harmless"
run_guard --staged; check "Key ID in an AuthKey file name is not echoed" 1 'forbidden-path' "KEYID9999"

new_repo; stage Config/Local.example.xcconfig "TEAM ="
run_guard --staged; check "Local.example.xcconfig is allowed" 0

new_repo; stage "dir with space/file name.txt" "$DENY_WORD"
run_guard --staged; check "denylist hit in file with spaces" 1 '^dir with space/file name\.txt:1: denylist'
check "denylist output hides the string" 1 '' "$DENY_WORD"

new_repo; stage up.txt "see ZQ9FIXTURENAME here"
run_guard --staged; check "denylist is case-insensitive" 1 '^up\.txt:1: denylist'

new_repo; stage ${DENY_WORD}.txt "innocent"
run_guard --staged; check "denylist matches file names too" 1 'denylist'
check "name hit output hides the string" 1 '' "$DENY_WORD"

new_repo; rm "$R/.local/denylist.txt"; stage ok.txt "x"
run_guard --staged; check "missing denylist fails outside CI" 1 'denylist'

new_repo; printf '# only comments\n\n' > "$R/.local/denylist.txt"; stage ok.txt "x"
run_guard --staged; check "empty denylist fails outside CI" 1 'denylist'

new_repo; rm "$R/.local/denylist.txt"; stage ok.txt "x"
OUT="$(cd "$R" && CI=true /bin/bash Scripts/guard.sh --staged 2>&1)"; RC=$?
check "missing denylist is skipped when CI=true" 0

new_repo; stage ok.txt "x"
(cd "$R" && git commit -q -m "first" )
stage leak.txt "$PEM_LINE"
(cd "$R" && git commit -q -m "add leak" && git rm -q leak.txt && git commit -q -m "remove leak")
run_guard --range "HEAD~2..HEAD"; check "--range catches a secret added then removed" 1 '^leak\.txt:1: '
check "--range output hides the secret" 1 '' "PRIVATE KEY"
run_guard --range "HEAD~1..HEAD"; check "--range over a clean commit passes" 0

new_repo; stage ok.txt "x"
(cd "$R" && git commit -q -m "first" && git commit -q --allow-empty -m "mentions $DENY_WORD")
run_guard --range "HEAD~1..HEAD"; check "--range flags a denylisted commit message" 1 'denylist'
check "message hit output hides the string" 1 '' "$DENY_WORD"

new_repo; stage ok.txt "x"
(cd "$R" && git -c user.email="$DENY_WORD@example.invalid" commit -q -m "first")
run_guard --range "HEAD"; check "--range flags a denylisted author identity" 1 'denylist'

new_repo; stage AuthKey_QQQ111.p8 "x"
(cd "$R" && git commit -q -m "oops")
run_guard --range "HEAD"; check "--range (root commit) catches forbidden path" 1 'forbidden-path'

new_repo; stage tracked.txt "$PEM_LINE"
(cd "$R" && git commit -q -m "t")
run_guard --tree; check "--tree catches tracked secret" 1 '^tracked\.txt:1: '

new_repo; stage ok.txt "fine"
(cd "$R" && git commit -q -m "t" && printf '%s\n' ".local/" > .gitignore && git add .gitignore && git commit -q -m g \
    && printf '%s\n' "$PEM_LINE" > .local/real.txt)
run_guard --tree; check "--tree ignores untracked .local content" 0

new_repo; stage ok.txt "fine"
(cd "$R" && git commit -q -m "t")
run_guard --tree; check "--tree passes on clean repository" 0


# --- round 1 findings -------------------------------------------------------------------------
# A real-shaped PEM block (assembled at run time) so that gitleaks itself reports the file.
pem_block() {
    printf '%s\n' "${D5}BEGIN ""PRIVATE KEY${D5}"
    head -c 150 /dev/urandom | base64
    printf '%s\n' "${D5}END ""PRIVATE KEY${D5}"
}

# Finding 2: gitleaks lines must not print private names either.
new_repo; stage "AuthKey_KEYID7777.p8" "$(pem_block)"
run_guard --staged; check "gitleaks-reported AuthKey file: finding present" 1 'gitleaks-'
check "gitleaks-reported AuthKey file: Key ID not printed" 1 '' "KEYID7777"

new_repo; stage "${DENY_WORD}-notes.pem" "$(pem_block)"
run_guard --staged; check "gitleaks-reported file named after a denylisted word: finding present" 1 'gitleaks-'
check "gitleaks-reported file named after a denylisted word: name not printed" 1 '' "$DENY_WORD"

# Finding 3: non-ASCII denylist entry, different case, with LC_ALL=C in the environment.
new_repo
printf '\303\207x9fixt\303\274re\n' > "$R/.local/denylist.txt"
stage na.txt "$(printf 'x \303\247X9FIXT\303\234RE y')"
run_guard --staged; check "non-ASCII denylist entry matches in another case under LC_ALL=C" 1 '^na\.txt:1: denylist'

# Finding 1: a commit already on remote A is still scanned when pushed to a new remote B.
LATER_WORD="Yk4latername"
new_repo
(
    cd "$R" || exit 1
    mkdir -p .githooks && cp "$HERE/../../.githooks/pre-push" .githooks/pre-push
    git init -q --bare "$ROOT/A$N.git" && git init -q --bare "$ROOT/B$N.git"
    printf 'clean\n' > a.txt && git add a.txt && git commit -q -m one
    printf 'mentions %s\n' "$LATER_WORD" > b.txt && git add b.txt && git commit -q -m two
    git branch -M main
    git remote add A "$ROOT/A$N.git" && git remote add B "$ROOT/B$N.git"
    git -c core.hooksPath=/dev/null push -q A main
)
SHA="$(cd "$R" && git rev-parse HEAD)"
ZERO=0000000000000000000000000000000000000000
OUT="$(cd "$R" && printf 'refs/heads/main %s refs/heads/main %s\n' "$SHA" "$ZERO" | env -u CI LC_ALL=C /bin/bash .githooks/pre-push B "$ROOT/B$N.git" 2>&1)"; RC=$?
check "pre-push to B passes while the word is not yet on the denylist" 0
printf '%s\n' "$LATER_WORD" >> "$R/.local/denylist.txt"
OUT="$(cd "$R" && printf 'refs/heads/main %s refs/heads/main %s\n' "$SHA" "$ZERO" | env -u CI LC_ALL=C /bin/bash .githooks/pre-push B "$ROOT/B$N.git" 2>&1)"; RC=$?
check "pre-push to a new remote B rescans commits that are already on remote A" 1 'denylist'
OUT="$(cd "$R" && printf 'refs/heads/main %s refs/heads/main %s\n' "$SHA" "$SHA" | env -u CI LC_ALL=C /bin/bash .githooks/pre-push A "$ROOT/A$N.git" 2>&1)"; RC=$?
check "pre-push to A, whose tip equals the pushed commit, has nothing new to scan" 0

# Finding 9: every .guard-allowlist entry is anchored at both ends.
bad=0
while IFS=$'\t' read -r r p l; do
    case "$r" in "" | "#"*) continue ;; esac
    case "$l" in ^*\$) ;; *) bad=1 ;; esac
done < "$HERE/../../.guard-allowlist"
RC=$bad; OUT=""; check "guard allowlist line regexes are anchored with ^ and \$" 0

# gitleaks missing => non-zero (2), never silent success
new_repo; stage ok.txt "x"
OUT="$(cd "$R" && env -u CI PATH=/usr/bin:/bin /bin/bash Scripts/guard.sh --staged 2>&1)"; RC=$?
if command -v gitleaks >/dev/null 2>&1 && ! PATH=/usr/bin:/bin command -v gitleaks >/dev/null 2>&1; then
    check "missing gitleaks exits non-zero with a clear message" 2 'gitleaks'
else
    echo "skip gitleaks-missing test (gitleaks lives in a system path here)"
fi

# --- final review: --text mode, commit-msg hook, more forbidden paths ---------------------------
run_text() { # text; sets OUT and RC
    OUT="$(cd "$R" && printf '%s\n' "$1" | env -u CI LC_ALL=C /bin/bash Scripts/guard.sh --text 2>&1)"
    RC=$?
}
new_repo
run_text "fix: a clean message"; check "--text passes clean text" 0
run_text "fix: line one
mentions $DENY_WORD here"; check "--text flags a denylisted word with its line" 1 '^text:2: denylist'
check "--text output hides the string" 1 '' "$DENY_WORD"
run_text "see ZQ9FIXTURENAME"; check "--text denylist is case-insensitive" 1 'denylist'
run_text "body $PEM_LINE"; check "--text applies the content rules" 1 '^text:1: private-key-block'
check "--text output hides the secret" 1 '' "PRIVATE KEY"
run_text "token $STRIPE_LIKE"; check "--text flags a secret-key prefix" 1 'secret-key-prefix' "$STRIPE_LIKE"
run_text ""; check "--text passes empty input" 0
new_repo; rm "$R/.local/denylist.txt"
run_text "fix: anything"; check "--text fails closed without a denylist" 1 'denylist-missing-or-empty'
new_repo
OUT="$(cd "$R" && printf 'x\n' | env -u CI PATH=/usr/bin:/bin /bin/bash Scripts/guard.sh --text 2>&1)"; RC=$?
if command -v gitleaks >/dev/null 2>&1 && ! PATH=/usr/bin:/bin command -v gitleaks >/dev/null 2>&1; then
    check "--text without gitleaks exits 2" 2 'gitleaks'
else
    echo "skip --text gitleaks-missing test (gitleaks lives in a system path here)"
fi

new_repo
(
    cd "$R" || exit 1
    mkdir -p .githooks && cp "$HERE/../../.githooks/commit-msg" .githooks/commit-msg && chmod +x .githooks/commit-msg
    git config core.hooksPath .githooks
    printf 'x\n' > a.txt && git add a.txt
)
OUT="$(cd "$R" && env -u CI git commit -q -m "fix: mentions $DENY_WORD" 2>&1)"; RC=$?
[ "$RC" != 0 ] && RC=1
check "commit-msg hook refuses a denylisted message" 1 'text:1: denylist' "$DENY_WORD"
OUT="$(cd "$R" && git rev-list --count --all 2>/dev/null)"; RC=0
[ "$OUT" = "" ] || [ "$OUT" = 0 ] || RC=1
check "commit-msg hook: nothing was committed" 0
OUT="$(cd "$R" && env -u CI git commit -q -m "fix: a clean message" 2>&1)"; RC=$?
check "commit-msg hook allows a clean message" 0
OUT="$(cd "$R" && env -u CI /bin/bash .githooks/commit-msg "$R/does-not-exist" 2>&1)"; RC=$?
check "commit-msg hook fails closed without a message file" 1 'no readable message file'
grep -q 'commit-msg' "$HERE/../setup-dev.sh"; RC=$?; OUT=""
check "setup-dev.sh makes the commit-msg hook executable" 0

for f in "dist/App.ipa" "build/App.xcarchive/Info.plist" "App.app.dSYM/Contents/Info.plist" "Profiles/dev.provisionprofile" \
    "x.mobileprovision" "certs/signing.key" ".env.production" "sub/.env.test" ".env"; do
    new_repo; stage "$f" "harmless"
    run_guard --staged; check "forbidden path fails: $f" 1 'forbidden-path'
done

# unknown option
new_repo
run_guard --bogus; check "unknown option exits non-zero" 2

echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" = 0 ]
