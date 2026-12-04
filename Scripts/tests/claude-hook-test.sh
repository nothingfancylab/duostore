#!/bin/bash
# Tests Scripts/claude-hooks/pre-bash.sh by piping sample hook JSON into it. Never reads real private files.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
HOOK="$HERE/../claude-hooks/pre-bash.sh"
GUARD="$HERE/../guard.sh"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
unset CI
PASS=0; FAIL=0
D5='-----'
PEM_LINE="${D5}BEGIN ""PRIVATE KEY${D5}"

# A throwaway project the hook treats as CLAUDE_PROJECT_DIR.
P="$ROOT/proj"
mkdir -p "$P/Scripts" "$P/.local"
cp "$GUARD" "$P/Scripts/guard.sh"
printf '%s\n' "invented-private-word" > "$P/.local/denylist.txt"
(cd "$P" && git init -q . && git config user.name T && git config user.email t@example.invalid)

hook() { # command string -> RC, ERR
    local json
    json="$(jq -n --arg c "$1" '{hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}')"
    ERR="$(printf '%s' "$json" | CLAUDE_PROJECT_DIR="$P" "$HOOK" 2>&1 >/dev/null)"
    RC=$?
}
expect() { # want description command
    hook "$3"
    if [ "$RC" = "$1" ]; then PASS=$((PASS + 1)); echo "ok   $2"; else FAIL=$((FAIL + 1)); echo "FAIL $2 (rc=$RC want=$1): $3"; fi
}

expect 2 "cat of the denylist is blocked" "cat .local/denylist.txt"
expect 0 "ls is allowed" "ls"
expect 0 "ls -la Scripts is allowed" "ls -la Scripts"
expect 0 "existence check with test -s" "test -s .local/denylist.txt"
expect 0 "existence check with [ -s ]" "[ -s .local/denylist.txt ] && echo yes"
expect 0 "mkdir -p .local" "mkdir -p .local"
expect 0 "git check-ignore on .local" "git check-ignore -q .local/x"
expect 0 "running the guard" "Scripts/guard.sh --tree"
expect 0 "running setup" "Scripts/setup-dev.sh"
expect 2 "existence check chained with a read is blocked" "test -s .local/denylist.txt && cat .local/denylist.txt"
expect 2 "grep -r into .local" "grep -r foo ./.local"
expect 2 "cd into .local" "cd .local && ls"
expect 2 "absolute project path to .local" "cat /some/where/duostore/.local/notes.md"
expect 2 "copy out of .local" "cp .local/denylist.txt /tmp/x"
expect 2 "redirect into .local" "echo x > .local/a.txt"
expect 2 "cd then cat denylist by name" "cat denylist.txt"
expect 2 "key file .p8" "cat AuthKey_ABC123.p8"
expect 2 "key file .pem" "head -c 20 server.pem"
expect 2 "service account json" "cat play-service-account.json"
expect 2 "Local.xcconfig" "cat Config/Local.xcconfig"
expect 2 "GoogleService-Info.plist" "cat GoogleService-Info.plist"
expect 2 "dotenv" "source .env"
expect 0 ".env.example is fine" "cat .env.example"
expect 2 "keychain secret read" "security find-generic-password -s something -w"
expect 0 "home-level ~/.local is fine" "~/.local/bin/uv run foo"
expect 0 "home-level \$HOME/.local is fine" 'cat $HOME/.local/share/x'
expect 0 "git status" "git status"
expect 0 "git log mentions no commit verb as git subcommand" "git log --oneline -5"
expect 0 "swift test" "swift test --package-path Packages/DuostoreKit"
expect 0 "jq on a key field is fine" "jq '.key' file.json"

# raw (non-JSON) input is scanned as text
ERR="$(printf '%s' 'cat .local/denylist.txt' | CLAUDE_PROJECT_DIR="$P" "$HOOK" 2>&1 >/dev/null)"; RC=$?
if [ "$RC" = 2 ]; then PASS=$((PASS + 1)); echo "ok   raw non-JSON input still blocked"; else FAIL=$((FAIL + 1)); echo "FAIL raw input (rc=$RC)"; fi

# git commit / push run the guard
(cd "$P" && printf 'hello\n' > a.txt && git add a.txt)
expect 0 "git commit with clean staged files" "git commit -s -m 'chore: x'"
(cd "$P" && git commit -q -m first)
(cd "$P" && printf '%s\n' "$PEM_LINE" > b.txt && git add b.txt)
expect 2 "git commit with a secret staged is blocked" "git commit -s -m 'chore: y'"
expect 2 "git -C . commit with a secret staged is blocked" "git -C . commit -m y"
expect 2 "chained add and commit still triggers the guard" "echo a && git commit -m y"
case "$ERR" in *"b.txt:1:"*) PASS=$((PASS + 1)); echo "ok   block message names file:line";; *) FAIL=$((FAIL + 1)); echo "FAIL block message"; echo "$ERR";; esac
case "$ERR" in *"PRIVATE KEY"*) FAIL=$((FAIL + 1)); echo "FAIL block message leaked the secret";; *) PASS=$((PASS + 1)); echo "ok   block message hides the secret";; esac
expect 2 "--no-verify is refused" "git commit --no-verify -m z"
(cd "$P" && git commit -q -m "bad" 2>/dev/null; git reset -q --hard; git add -A 2>/dev/null)
(cd "$P" && printf '%s\n' "$PEM_LINE" > c.txt && git add c.txt && git -c core.hooksPath=/dev/null commit -q -m "leak")
expect 2 "git push with an unpushed secret commit is blocked" "git push origin main"
expect 2 "git push --no-verify is refused" "git push --no-verify"

# --- round 1 findings -------------------------------------------------------------------------
# Finding 4: no jq, or no command field => block (fail closed), never scan raw text.
NOJQ="$ROOT/nojq"; mkdir -p "$NOJQ"
for t in sed grep cat dirname cut tr head sort; do ln -s "$(command -v $t)" "$NOJQ/$t"; done
ERR="$(printf '%s' '{"tool_input":{"command":"ls"}}' | env PATH="$NOJQ" CLAUDE_PROJECT_DIR="$P" /bin/bash "$HOOK" 2>&1 >/dev/null)"; RC=$?
if [ "$RC" = 2 ]; then PASS=$((PASS + 1)); echo "ok   missing jq blocks"; else FAIL=$((FAIL + 1)); echo "FAIL missing jq blocks (rc=$RC)"; fi
NOAWK="$ROOT/noawk"; mkdir -p "$NOAWK"
for t in sed grep cat dirname cut tr head sort jq; do ln -s "$(command -v $t)" "$NOAWK/$t"; done
ERR="$(printf '%s' '{"tool_input":{"command":"ls"}}' | env PATH="$NOAWK" CLAUDE_PROJECT_DIR="$P" /bin/bash "$HOOK" 2>&1 >/dev/null)"; RC=$?
if [ "$RC" = 2 ]; then PASS=$((PASS + 1)); echo "ok   missing awk blocks"; else FAIL=$((FAIL + 1)); echo "FAIL missing awk blocks (rc=$RC)"; fi
FAKEAWK="$ROOT/badawk"; mkdir -p "$FAKEAWK"
for t in sed grep cat dirname cut tr head sort jq; do ln -s "$(command -v $t)" "$FAKEAWK/$t"; done
printf '#!/bin/sh\nexit 3\n' > "$FAKEAWK/awk"; chmod +x "$FAKEAWK/awk"
ERR="$(printf '%s' '{"tool_input":{"command":"ls"}}' | env PATH="$FAKEAWK" CLAUDE_PROJECT_DIR="$P" /bin/bash "$HOOK" 2>&1 >/dev/null)"; RC=$?
if [ "$RC" = 2 ]; then PASS=$((PASS + 1)); echo "ok   a failing parser blocks"; else FAIL=$((FAIL + 1)); echo "FAIL a failing parser blocks (rc=$RC)"; fi
ERR="$(printf '%s' '{"tool_input":{}}' | CLAUDE_PROJECT_DIR="$P" "$HOOK" 2>&1 >/dev/null)"; RC=$?
if [ "$RC" = 2 ]; then PASS=$((PASS + 1)); echo "ok   empty command field blocks"; else FAIL=$((FAIL + 1)); echo "FAIL empty command field (rc=$RC)"; fi
ERR="$(printf '%s' 'not json at all' | CLAUDE_PROJECT_DIR="$P" "$HOOK" 2>&1 >/dev/null)"; RC=$?
if [ "$RC" = 2 ]; then PASS=$((PASS + 1)); echo "ok   non-JSON input blocks"; else FAIL=$((FAIL + 1)); echo "FAIL non-JSON input (rc=$RC)"; fi

# Finding 5: short-flag bypasses of the hooks, and -a, are refused for commit.
(cd "$P" && git reset -q --hard && printf 'ok\n' > d.txt && git add d.txt)
expect 2 "commit -n is refused" "git commit -n -m x"
expect 2 "commit -anm cluster is refused" "git commit -anm x"
expect 2 "commit -sn cluster is refused" "git commit -sn -m x"
expect 2 "commit -am is refused" "git commit -am x"
expect 2 "commit --all is refused" "git commit --all -m x"
expect 0 "commit -s -m with a clean index is still allowed" "git commit -s -m 'fix: a normal message'"

# Finding 6: recursive reads over the project root.
expect 2 "grep -rn over ." "grep -rn somestring ."
expect 2 "grep -R with no path" "grep -R somestring"
expect 2 "grep -r over *" "grep -ri foo *"
expect 2 "grep -r over ./" "grep -r foo ./"
expect 2 "find . -exec cat" "find . -type f -exec cat {} +"
expect 2 "find with no root and -exec" "find -type f -exec cat {} +"
expect 2 "rg --no-ignore" "rg --no-ignore foo"
expect 2 "rg -uu" "rg -uu foo"
expect 2 "tar of the root" "tar cf out.tar ."
expect 2 "cp -r of the root" "cp -r . /tmp/elsewhere"
expect 0 "grep -rn in a subdirectory" "grep -rn foo Packages/DuostoreKit"
expect 0 "grep (not recursive) in a file" "grep -n foo Scripts/guard.sh"
expect 0 "git grep" "git grep -n foo"
expect 0 "rg normal" "rg foo Packages"
expect 0 "find with a subdirectory root and -exec" "find Packages -name '*.swift' -exec wc -l {} +"
expect 2 "find . -name lists names under the private folder too" "find . -name '*.swift'"
expect 0 "git ls-files piped to xargs grep" "git ls-files | xargs grep -n foo"
expect 0 "pipeline grep, not recursive" "ls | grep foo"

# Finding 1 (hook side): a push to a new remote B rescans commits that are already on remote A.
P="$ROOT/proj2"
mkdir -p "$P/Scripts" "$P/.local"
cp "$GUARD" "$P/Scripts/guard.sh"
printf '%s\n' "invented-private-word" > "$P/.local/denylist.txt"
(cd "$P" && git init -q . && git config user.name T && git config user.email t@example.invalid \
    && printf 'word invented-private-word\n' > e.txt && git add e.txt \
    && git -c core.hooksPath=/dev/null commit -q -m leak2 \
    && git init -q --bare "$ROOT/hookA.git" && git init -q --bare "$ROOT/hookB.git" \
    && git branch -M main && git remote add A "$ROOT/hookA.git" && git remote add B "$ROOT/hookB.git" \
    && git -c core.hooksPath=/dev/null push -q A main)
expect 2 "git push B main rescans what is already on A" "git push B main"
expect 2 "git push with no remote falls back to the full history" "git push"

# --- round 2: git commit/push anywhere in the command text ------------------------------------
expect 2 "subshell commit -n" "(git commit -n -m x)"
expect 2 "backtick commit -n" '`git commit -n -m x`'
expect 2 "command substitution commit -n" 'echo $(git commit -n -m x)'
expect 2 "brace group commit -n" "{ git commit -n -m x; }"
expect 2 "if/then commit -n" "if true; then git commit -n -m x; fi"
expect 2 "wrapper command commit -n" "timeout 60 git commit -n -m x"
expect 2 "bash -c commit -n" 'bash -c "git commit -n -m x"'
expect 2 "subshell push --no-verify" "(git push --no-verify)"
expect 2 "abbreviated --no-veri" "git commit --no-veri -m x"
expect 2 "abbreviated --no-v on push" "git push --no-v origin main"
expect 2 "hooksPath override on commit" "git -c core.hooksPath=/dev/null commit -m x"
expect 2 "bash -c push to a remote whose history holds a private string" 'bash -c "git push B main"'
expect 2 "commit -a inside a subshell" "(git commit -am x)"
expect 0 "plain commit with a clean index still allowed" "git commit -s -m 'chore: fine'"
expect 2 "a quoted mention of a blocked form is blocked by the quote-blind pass" 'git commit -s -m "fix; grep -r foo ."'
expect 0 "message text with -a inside quotes is not a flag" 'git commit -s -m "explain the -a flag"'
expect 2 "git grep --no-index is refused" "git grep --no-index foo"
expect 2 "git grep --untracked is refused" "git grep --untracked foo"
expect 2 "git grep --no-exclude-standard is refused" "git grep --untracked --no-exclude-standard foo"
expect 0 "git grep tracked files is fine" "git grep -n foo -- Packages"

# --- round 3: path-qualified git, quoted flags, abbreviated git grep flags ---------------------
expect 2 "absolute path git commit -n" "/usr/bin/git commit -n -m x"
expect 2 "homebrew path git push --no-verify" "/opt/homebrew/bin/git push --no-verify"
expect 2 "relative path git commit -n" "./git commit -n -m x"
expect 2 "quoted -n flag" 'git commit "-n" -m x'
expect 2 "single-quoted --no-verify" "git commit '--no-verify' -m x"
expect 2 "quoted cluster -an" 'git commit "-an" -m x'
expect 2 "partly quoted long flag" 'git commit --no-"verify" -m x'
expect 2 "quoted hooks override" 'git -c "core.hooksPath=/dev/null" commit -m x'
expect 2 "path git with a quoted flag in a subshell" '(/usr/bin/git push "--no-verify")'
expect 0 "path git plain commit with a clean index" "/usr/bin/git commit -s -m 'chore: fine'"
expect 2 "git grep abbreviated --no-ind" "git grep --no-ind foo"
expect 2 "git grep abbreviated --untr" "git grep --untr foo"
expect 2 "git grep abbreviated --no-exclude" "git grep --no-exclude foo"
expect 2 "path git grep --no-index" "/usr/bin/git grep --no-index foo"

# --- final review: recursive listings and reads over the root -----------------------------------
P="$ROOT/proj"
mkdir -p "$P/Packages/Sub" "$P/docs"
expect 2 "find piped to xargs grep" "find . -type f | xargs grep foo"
expect 2 "find -print0 to xargs -0 cat" 'find . -name "*.txt" -print0 | xargs -0 cat'
expect 2 "find inside \$(...)" 'cat $(find . -type f -name "*.md")'
expect 2 "find inside a quoted \$(...)" 'cat "$(find . -type f)"'
expect 2 "find inside backticks" 'wc -l `find . -type f`'
expect 2 "find in a for loop" 'for f in $(find .); do cat "$f"; done'
expect 2 "find with no root (defaults to .)" "find -type f"
expect 2 "find over the absolute project root" "find $P -type f"
expect 2 "find over a parent of the project" "find $ROOT -name x"
expect 2 "find over /" "find / -name x"
HOME="$ROOT" expect 2 "find over a home-relative parent" "find ~ -name x"
HOME="$ROOT" expect 2 "find over ~/ a parent" "find ~/proj -name x"
expect 2 "find over a glob" "find * -type f"
expect 2 "find over a path with .." "find Packages/.. -type f"
expect 2 "find over a variable" 'find "$PWD" -type f'
expect 2 "find after a cd is ambiguous" "cd Packages && find Sub -type f"
expect 2 "find exclusion not directly after the root" "find . -type f -path ./.local -prune -o -print"
expect 2 "find exclusion with -depth (prune has no effect)" "find . -path ./.local -prune -o -depth -print"
expect 2 "find exclusion with -delete" "find . -path ./.local -prune -o -name x -delete"
expect 2 "find exclusion with BSD -d" "find -d . -path ./.local -prune -o -print"
expect 2 "find exclusion with a second root that is the project" "find . $P -path ./.local -prune -o -print"
expect 2 "find exclusion of a different folder" "find . -path ./.git -prune -o -print"
expect 2 "find inside bash -c" "bash -c 'find . -type f | xargs cat'"
expect 2 "sudo find" "sudo find . -type f"
expect 2 "xargs running find" "echo . | xargs find"
expect 0 "find with the exclusion" "find . -path ./.local -prune -o -name '*.swift' -print"
expect 0 "find with the quoted exclusion piped to xargs" "find . -path './.local' -prune -o -type f -print0 | xargs -0 grep -l foo"
expect 0 "find with the exclusion in \$(...)" 'wc -l $(find . -path ./.local -prune -o -name "*.sh" -print)'
expect 0 "find on a subdirectory piped to xargs" "find Packages -type f | xargs grep foo"
expect 0 "find on a subdirectory in a loop" 'for f in $(find docs -name "*.md"); do wc -l "$f"; done'
expect 0 "find on an absolute subdirectory" "find $P/Packages -name x"
expect 0 "find outside the project" "find /usr/share/man -name x"
expect 2 "ls -R" "ls -R"
expect 2 "ls -laR ." "ls -laR ."
expect 2 "ls --recursive of the root" "ls --recursive $P"
expect 2 "ls -R of a parent" "ls -R .."
expect 0 "ls -R of a subdirectory" "ls -R Packages"
expect 0 "ls -la of the root (not recursive)" "ls -la ."
expect 2 "tree" "tree"
expect 2 "tree -a" "tree -a"
expect 2 "tree of the root" "tree -L 3 ."
expect 2 "tree with only option values" "tree --charset ascii"
expect 0 "tree of a subdirectory" "tree -L 2 Packages"
expect 2 "du -a" "du -a"
expect 2 "du -ah of the root" "du -ah ."
expect 0 "du -a of a subdirectory" "du -a Packages"
expect 0 "du -sh of the root (no file names)" "du -sh ."
expect 2 "fd -I" "fd -I foo"
expect 2 "fd --no-ignore" "fd --no-ignore foo"
expect 2 "fd -HI cluster" "fd -HI foo"
expect 2 "fd -u" "fd -u foo"
expect 0 "fd default" "fd foo Packages"
expect 2 "ag -u" "ag -u foo"
expect 2 "ag --unrestricted" "ag --unrestricted foo"
expect 2 "ag -U" "ag -U foo"
expect 0 "ag default" "ag foo"
expect 2 "rg --no-ignore-vcs" "rg --no-ignore-vcs foo"
expect 2 "rg -iuu cluster" "rg -iuu foo"
expect 2 "rg --unrestricted" "rg --unrestricted foo"
expect 0 "rg default" "rg -n foo"
expect 2 "git status --ignored" "git status --ignored"
expect 2 "git status --ignored=matching" "git status --short --ignored=matching"
expect 2 "git -C . status --ignored" "git -C . status --ignored"
expect 0 "git status --short" "git status --short"
expect 2 "git ls-files --others" "git ls-files --others"
expect 2 "git ls-files -o" "git ls-files -o"
expect 2 "git ls-files -co cluster" "git ls-files -co"
expect 2 "git ls-files -o -i --exclude-standard (ignored files)" "git ls-files -o -i --exclude-standard"
expect 2 "git ls-files --ignored" "git ls-files --ignored --exclude-standard -o"
expect 0 "git ls-files (tracked)" "git ls-files"
expect 0 "git ls-files -z" "git ls-files -z Packages"
expect 0 "git ls-files -o --exclude-standard" "git ls-files -o --exclude-standard"
expect 2 "git clean -fdx" "git clean -fdx"
expect 2 "git clean -X" "git clean -f -X"
expect 2 "git clean -ndx (dry run lists)" "git clean -ndx"
expect 0 "git clean -fd" "git clean -fd"
expect 0 "git grep default" "git grep -n foo"
expect 2 "a quoted find mention is blocked by the quote-blind pass" 'git log --grep "(find . | xargs)" --oneline'

# --- final review: text sent to GitHub, commit command text ------------------------------------
GHWORD="invented-private-word"
printf 'body that mentions %s\n' "$GHWORD" > "$P/docs/body-bad.md"
printf 'a clean body\n' > "$P/docs/body-ok.md"
expect 2 "gh pr create with a private string in the body" "gh pr create --title t --body 'see $GHWORD'"
case "$ERR" in *"$GHWORD"*) FAIL=$((FAIL + 1)); echo "FAIL gh block message leaked the string";; *) PASS=$((PASS + 1)); echo "ok   gh block message hides the string";; esac
expect 2 "gh pr create with a private string in the title" "gh pr create --title '$GHWORD' --body ok"
expect 2 "gh issue create" "gh issue create --title x --body \"$GHWORD\""
expect 2 "gh issue comment" "gh issue comment 3 --body '$GHWORD'"
expect 2 "gh pr comment" "gh pr comment 3 -b '$GHWORD'"
expect 2 "gh pr review" "gh pr review 3 --comment -b '$GHWORD'"
expect 2 "gh pr edit" "gh pr edit 3 --body '$GHWORD'"
expect 2 "gh release create" "gh release create v1 --notes '$GHWORD'"
expect 2 "gh release edit" "gh release edit v1 --notes '$GHWORD'"
expect 2 "gh api with a body field" "gh api repos/o/r/issues -f body='$GHWORD'"
expect 2 "gh pr create with a body file holding the string" "gh pr create --title t --body-file docs/body-bad.md"
expect 2 "gh api with a field read from a file" "gh api repos/o/r/issues -F body=@docs/body-bad.md"
expect 2 "gh api with --input file" "gh api repos/o/r/issues --input docs/body-bad.md"
expect 2 "gh body from stdin cannot be checked" "gh pr create --title t --body-file -"
expect 2 "gh body file that does not exist" "gh pr create --title t --body-file docs/missing.md"
expect 2 "gh pr create with a secret-shaped body" "gh pr create --title t --body '$PEM_LINE'"
expect 0 "gh pr create with a clean body" "gh pr create --title 'fix: x' --body 'All clean.'"
expect 0 "gh pr create with a clean body file" "gh pr create --title t --body-file docs/body-ok.md"
expect 0 "gh api with a clean field" "gh api repos/o/r/issues -f title=ok -F labels=bug"
expect 0 "gh pr view" "gh pr view 3"
(cd "$P" && git reset -q --hard 2>/dev/null; printf 'fine\n' > f.txt && git add f.txt)
expect 2 "git commit whose message holds a private string" "git commit -s -m 'fix: $GHWORD'"
expect 0 "git commit with a clean message" "git commit -s -m 'fix: clean'"

# --- follow-up: abbreviations, stash, gh text, dot globs, rsync values, ack ---------------------
expect 2 "git ls-files --other" "git ls-files --other"
expect 2 "git ls-files --oth" "git ls-files --oth"
expect 2 "git ls-files --ot" "git ls-files --ot"
expect 2 "git ls-files --ig" "git ls-files --ig --exclude-standard -o"
expect 2 "git ls-files --ignore" "git ls-files --ignore -o --exclude-standard"
expect 2 "git ls-files --other with --exclude (not standard)" "git ls-files --other --exclude '*.x'"
expect 0 "git ls-files --other --exclude-standard" "git ls-files --other --exclude-standard"
expect 0 "git ls-files --oth --exclude-stand" "git ls-files --oth --exclude-stand"
expect 0 "git ls-files --others --exclude-standard" "git ls-files --others --exclude-standard"
expect 2 "git stash -a" "git stash -a"
expect 2 "git stash --all" "git stash --all"
expect 2 "git stash push --al" "git stash push --al"
expect 2 "git stash push -ua cluster" "git stash push -ua"
expect 0 "git stash" "git stash"
expect 0 "git stash -u" "git stash -u"
expect 0 "git stash list" "git stash list"
expect 2 "gh pr merge with a private subject" "gh pr merge 3 --subject '$GHWORD'"
expect 2 "gh pr merge -t" "gh pr merge 3 -t '$GHWORD' -b ok"
expect 2 "gh pr merge --body" "gh pr merge 3 --body '$GHWORD'"
expect 2 "gh issue close --comment" "gh issue close 3 --comment '$GHWORD'"
expect 2 "gh pr close -c" "gh pr close 3 -c '$GHWORD'"
expect 0 "gh pr merge clean" "gh pr merge 3 --squash --subject 'fix: clean'"
expect 2 "gh body from \$(...)" 'gh pr create --title t --body "$(cat notes.md)"'
expect 2 "gh body from a heredoc substitution" "gh pr create --title t --body \"\$(cat <<'X'
text
X
)\""
expect 2 "gh body from backticks" 'gh issue comment 3 --body "`cat notes.md`"'
expect 2 "gh gist create" "gh gist create docs/body-ok.md"
expect 2 "gh gist create --public" "gh gist create --public -d x docs/body-ok.md"
expect 0 "gh pr create --body-file" "gh pr create --title t --body-file docs/body-ok.md"
expect 0 "gh pr view" "gh pr view 3 --json title"
expect 0 "gh run list --json" "gh run list --branch feat/app-shell --limit 5 --json databaseId,status,conclusion"
expect 0 "gh run view --log" "gh run view 123 --log"
expect 0 "gh run view --log-failed" "gh run view 123 --log-failed"
expect 0 "gh run watch" "gh run watch 123 --exit-status"
expect 0 "gh run download" "gh run download 123 -n ui-screenshots -D .build/shots"
expect 0 "gh api GET without a body" "gh api repos/actions/checkout/git/ref/tags/v4"
expect 0 "gh api GET with --jq" "gh api 'repos/o/r/tags?per_page=100' --jq '.[].name'"
expect 2 "ls .*" "ls -d .*"
expect 2 "cat .*/*" "cat .*/*"
expect 2 "head .[!.]*" "head .[!.]*"
expect 2 "tail ./.*" "tail ./.*"
expect 2 "less .*" "less .*"
expect 2 "grep over .*" "grep foo .*"
expect 2 "cp .* elsewhere" "cp -r .* /tmp/x"
expect 0 "grep with a quoted .* pattern" "grep -n '.*foo' Scripts/guard.sh"
expect 0 "ls" "ls"
expect 0 "ls -la" "ls -la"
expect 0 "ls App" "ls App"
expect 0 "cat README.md" "cat README.md"
expect 0 "cat a dot file by name" "cat .gitignore"
expect 2 "rsync with an option value before the root" "rsync -av --exclude .git . /tmp/dst"
expect 2 "rsync -e value before the root" "rsync -a -e ssh . host:dst"
expect 2 "cp with -t value form" "cp -R . /tmp/dst"
expect 0 "rsync of a subdirectory" "rsync -av --exclude .git Packages /tmp/dst"
expect 0 "cp into the root" "cp /tmp/a.txt ."
expect 2 "ack over the root" "ack foo"
expect 2 "ack over ." "ack foo ."
expect 0 "ack in a subdirectory" "ack foo Packages"
expect 2 "zgrep -r over the root" "zgrep -r foo ."
expect 2 "zgrep -R with no path" "zgrep -R foo"
expect 0 "zgrep on a file" "zgrep foo Scripts/guard.sh"
expect 0 "git status" "git status"

# --- quoted spans parsed left to right, quoted command words, lone sources, wrappers ------------
expect 2 "regression: middle segment between quoted strings" 'grep -n "x" Scripts/guard.sh; grep -r foo .; echo "done"'
expect 2 "regression: ls-files --others between quoted strings" 'Scripts/guard.sh "a"; git ls-files --others; echo "b"'
expect 2 "regression: tree between single-quoted strings" "run.sh 'a' && tree && echo 'b'"
expect 2 "regression: quoted command word grep" '"grep" -r foo . && Scripts/guard.sh'
expect 2 "regression: quoted command word git" "\"foo.sh\" && 'git' ls-files -o"
expect 2 "regression: ls -R between quoted strings" 'echo "== a ==" && Scripts/guard.sh --tree && ls -R && echo "== b =="'
expect 2 "regression: rsync with one source" "rsync -r ."
expect 2 "regression: rsync --list-only of the root" "rsync -a --list-only ./"
expect 2 "regression: cp with --target-directory" "cp -R --target-directory=/tmp/x ."
expect 2 "cp with -t" "cp -R -t /tmp/x ."
expect 2 "grep -r between double-quoted strings" 'echo "a"; grep -r foo .; echo "b"'
expect 2 "find between single-quoted strings" "cat 'README.md'; find . -type f; echo 'x'"
expect 2 "ls -R between quoted headings" 'echo "== a ==" && ls -R && echo "== b =="'
expect 2 "git stash -a between quoted strings" 'foo.sh "a"; git stash -a; echo "b"'
expect 2 "single-quoted grep" "'grep' -r foo ."
expect 2 "git ls-files with a quoted -o" 'git ls-files "-o"'
expect 2 "git ls-files with a quoted --others" "git ls-files '--others'"
expect 2 "git stash with a quoted -a" 'git stash "-a"'
expect 2 "nice -n 5 grep -r" "nice -n 5 grep -r foo ."
expect 2 "env -i grep -r" "env -i grep -r foo ."
expect 2 "env with an assignment and -u" "env -u HOME X=1 grep -r foo ."
expect 2 "time -p grep -r" "time -p grep -r foo ."
expect 2 "sudo -u x find" "sudo -u x find . -type f"
expect 2 "grep -d recurse" "grep -d recurse foo ."
expect 2 "grep --directories=recurse" "grep --directories=recurse foo ."
expect 2 "cp of ./." "cp -R ./. /tmp/x"
expect 2 'cp of $PWD/' 'cp -R $PWD/ /tmp/x'
expect 2 "tar -f before -c" "tar -f x.tar -c ."
expect 2 "gh issue reopen with private comment" "gh issue reopen 3 --comment '$GHWORD'"
expect 2 "gh -F glued to its file" "gh pr create --title t -Fdocs/body-bad.md"
expect 2 "gh --title from a substitution" 'gh pr create --title "$(cat notes.md)" --body-file docs/body-ok.md'
expect 2 "gh api -f field from a substitution" 'gh api repos/o/r/issues -f body="$(cat notes.md)"'
expect 0 "gh pr create then echo a substitution" 'gh pr create --title "fix: x" --body-file docs/body-ok.md && echo $(date)'
expect 0 "gh api path with a substitution" 'gh api repos/o/r/commits/$(git rev-parse HEAD)/check-runs'
expect 0 "rsync include and exclude values" "rsync -av --include '*.swift' --exclude '*' App/ /tmp/x"
expect 0 "ls of .*.yml" "ls -la .*.yml"
expect 0 "rg foo" "rg foo"
expect 0 "rg with a quoted pattern" 'rg -n "a.*b" App'
expect 0 "find in App" "find App -name '*.swift'"
expect 0 "git add a file" "git add App/Shell/Sidebar.swift"
expect 0 "git ls-files plain" "git ls-files"
expect 0 "git stash -u" "git stash -u"
expect 0 "gh pr list" "gh pr list --state open"
expect 0 "gh pr ready" "gh pr ready 3"
expect 0 "gh pr edit --body-file" "gh pr edit 3 --body-file docs/body-ok.md"
expect 0 "gh run list" "gh run list --limit 3"
expect 0 "verify: swift test" "swift test --package-path Packages/DuostoreKit"
expect 0 "verify: xcodegen" "xcodegen generate"
expect 0 "verify: xcodebuild" "xcodebuild -project Duostore.xcodeproj -scheme Duostore -configuration Debug -destination 'platform=macOS' build"
expect 0 "verify: lint" "swiftformat --lint . && swiftlint --strict"
expect 0 "verify: ui imports" "Scripts/check-no-ui-imports.sh"
expect 0 "verify: guard tree" "Scripts/guard.sh --tree"
expect 0 "verify: script suites" "bash Scripts/tests/guard-test.sh && bash Scripts/tests/claude-hook-test.sh"
expect 0 "echo with a quoted separator" 'echo "a; b" && ls App'
expect 0 "cd then ls" "cd App && ls"

# --- quote-blind second pass, unknown sources, fail closed ------------------------------------
expect 2 "comment with an apostrophe before grep -r" $'# don\'t touch\ngrep -r foo .'
expect 2 "trailing comment with an apostrophe" $'echo ok # it\'s done\ngrep -r foo .'
expect 2 "ls with a comment then ls -R" $'ls App # see what\'s there\nls -R'
expect 2 "comment with a double quote before find" $'# say "hi\nfind . -type f'
expect 2 "quoted heredoc with an apostrophe" $'cat <<\'EOF\'\nit\'s here\nEOF\ngrep -r foo .'
expect 2 "heredoc with a double quote" $'cat <<EOF\nsay "hi\nEOF\ntree'
expect 2 "commit heredoc then grep -r" $'git commit -s -F - <<\'EOF\'\nfix: don\'t drop rows\nEOF\ngrep -r foo .'
expect 2 "ANSI-C quoting" "echo \$'a\\'b'; grep -r foo ."
expect 2 "parameter default with a quoted brace" "echo \${x:-'}'}; grep -r foo ."
expect 2 "a 0x01 byte" $'echo a\001b; grep -r foo .'
expect 2 "cp of a quoted substitution" 'cp -R "$(pwd)" /tmp/x'
expect 2 "cp of a substitution with a slash" 'cp -R $(pwd)/ /tmp/x'
expect 2 "tar of a quoted substitution" 'tar czf x.tgz "$(pwd)"'
expect 2 "env by path" "/usr/bin/env grep -r foo ."
expect 2 "time by path" "/usr/bin/time grep -r foo ."
expect 2 "nice by path with -n" "/usr/bin/nice -n 5 find . -type f"
expect 2 "sudo then env by path" "sudo /usr/bin/env grep -r foo ."
expect 2 "leading stderr redirection" "2>/dev/null grep -r foo ."
expect 2 "leading output redirection" ">out.txt grep -r foo ."
expect 2 "leading input redirection" "</dev/null find . -type f"
expect 2 "redirection glued to the root" "grep -r foo .>out.txt"
expect 2 "xargs grep -r with input" "xargs grep -r foo < /dev/null"
expect 2 "gh release --notes-file with private text" "gh release create v1 --notes-file docs/body-bad.md"
expect 2 "gh body from a variable" 'B=$(cat docs/body-bad.md); gh pr create --title t --body "$B"'
expect 0 "commit with escaped quotes and a semicolon" 'git commit -s -m "fix(app): handle \"quoted\" names; keep order" -m "Co-Authored-By: X <noreply@example.invalid>"'
expect 0 "commit with an apostrophe" "git commit -s -m \"fix: don't drop rows\""
expect 0 "swift test piped to tail" "swift test --package-path Packages/DuostoreKit 2>&1 | tail -5"
expect 0 "gh run watch of a listed id" "id=\$(gh run list --branch b --limit 1 --json databaseId --jq '.[0].databaseId'); gh run watch \$id --exit-status"
expect 0 "for loop with sleep" 'for i in $(seq 1 20); do sleep 30; done'
expect 0 "git log with a format" "git log --format='%h %s' -5"
expect 0 "rg with an alternation" 'rg -n "foo|bar" App | head'
expect 0 "xcodebuild piped to grep and cut" 'xcodebuild -project D.xcodeproj -scheme D build 2>&1 | grep -E "error:|Test Case" | cut -c1-300'
expect 0 "sed -n range" 'sed -n "10,20p" README.md'
expect 0 "echo a quoted substitution" 'echo "$(date)"'
expect 0 "cd then git status" "cd /Users/x/proj && git status --short | head -3"
expect 0 "cut and tail" "cut -c1-600 /tmp/x.output | tail -8"
expect 0 "python heredoc" $'python3 - <<\'EOF\'\nprint("it\'s fine")\nEOF'
# --- dot globs quote-aware, more commands, diff -r, git add -f, negated excludes, gh, ../dir ----
expect 0 "gh run log piped through quoted regexes" "gh run view 123 --log 2>/dev/null | sed 's/^.*Z //' | grep -E \"Test Case .*(passed|failed)|Executed [0-9]+ tests\" | cut -c1-200 | tail -16"
expect 0 "grep with a quoted .* pattern on README" 'grep -n ".*" README.md | head'
expect 2 "ls .* unquoted" "ls .*"
expect 2 "cat .*/* unquoted" "cat .*/*"
expect 2 "cp of .[!.]*" "cp -R .[!.]* /tmp/x"
expect 2 "ls ./.*" "ls ./.*"
expect 2 "head .*/*" "head .*/*"
expect 2 "rm of .[!.]*" "rm -rf .[!.]*"
expect 2 "tar of .*" "tar cf x.tar .*"
expect 2 "xxd of .*/*" "xxd .*/*"
expect 2 "od of .*" "od -c .*"
expect 2 "strings of .*/*" "strings .*/*"
expect 2 "diff of .*" "diff .* /tmp/x"
expect 2 "xargs over .*" "xargs cat .*"
expect 2 "for loop over .*/*" 'for f in .*/*; do cat "$f"; done'
expect 2 "grep pattern then .* files" "grep foo .*"
expect 2 "diff -r with the root second" "diff -r /tmp/x ."
expect 2 "diff -r with the root first" "diff -r . /tmp/x"
expect 2 "diff --recursive" "diff --recursive . /tmp/x"
expect 2 "git add -f" "git add -f build.log"
expect 2 "git add --force" "git add --force build.log"
expect 2 "git add -Af cluster" "git add -Af"
expect 2 "git ls-files with a negated -x" "git ls-files -o -x '!*.txt'"
expect 2 "git ls-files with a negated --exclude" "git ls-files -o --exclude='!x'"
expect 2 "git clean with a negated -e" "git clean -n -e '!x'"
expect 2 "git status with a negated exclude" "git status --exclude='!x'"
expect 2 "gh secret set" "gh secret set TOKEN --body x"
expect 2 "gh variable set" "gh variable set NAME --body x"
expect 2 "gh workflow run with private field" "gh workflow run ci.yml -f note='$GHWORD'"
expect 2 "gh release upload" "gh release upload v1 docs/body-ok.md"
expect 2 "cp of ../ this directory" "cp -R ../proj /tmp/x"
expect 2 "tar of ../ this directory" "tar czf /tmp/x.tgz ../proj"
expect 0 "rm -rf .build" "rm -rf .build"
expect 0 "rm -rf .build/screenshots" "rm -rf .build/screenshots"
expect 0 "ls .github" "ls .github"
expect 0 "cat .gitignore" "cat .gitignore"
expect 0 "cat .swiftlint.yml" "cat .swiftlint.yml"
expect 0 "diff two files" "diff a.txt b.txt"
expect 0 "git add .gitignore" "git add .gitignore"
expect 0 "git add a source file" "git add App/x.swift"
expect 0 "tar xf" "tar xf x.tar"
expect 0 "open a screenshot" "open docs/screenshots/overview.png"
expect 0 "gh workflow list" "gh workflow list"
expect 0 "gh release list" "gh release list"
expect 0 "gh variable list" "gh variable list"
expect 0 "echo .*" "echo .*"
expect 0 "cp of a sibling with a different name" "cp -R ../other /tmp/x"
expect 0 "cp App sources with a glob" "cp App/*.swift /tmp/x"
expect 2 "input over 100 KB" "echo $(head -c 110000 /dev/zero | tr '\0' a)"

echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" = 0 ]
