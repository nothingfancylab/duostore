# Developing with real accounts

Duostore reads real App Store Connect, Google Play, RevenueCat and Firebase data. The repository is public, so the project keeps real keys, real exports and the names of real apps out of git by construction. This page is the rulebook and explains the guard rails.

## The rules

1. **One private folder.** `.local/` at the repository root is gitignored. It is the only place inside the project where real keys, real exports, real screenshots or notes about real apps may exist. Real keys normally live only in the Keychain, entered through the app; `.local/` is for files a live test needs.
2. **The denylist.** `.local/denylist.txt` holds one private string per line: real app names, bundle and package identifiers, Issuer ID, Key IDs, vendor number, RevenueCat project id, Firebase project and property ids, service account emails, personal emails. The guard fails if any tracked or staged content, any file name, any commit message or any commit author contains one of them (case-insensitive). The file is never committed. Blank lines and lines starting with `#` are ignored, so a private string that itself begins with `#` cannot be listed (put any other character before it, or list the part after the `#`). A missing or empty denylist is a failure on a developer machine; CI has no private strings and skips only that check.
3. **Fixtures are written by hand** with invented values. A response captured from a real account is never committed, even after editing.
4. **Live tests** are skipped unless `DUOSTORE_LIVE=1`, read credentials from the Keychain or `.local/`, never run in CI, and never write captured responses outside `.local/`.
5. **Screenshots in the repository** come only from the UI test in the `sample` scenario.
6. **Logs** never contain a credential, a token or a response body from a real account. `os.Logger` interpolations of anything from a source default to `.private`.

## Setup

```sh
Scripts/setup-dev.sh
```

This sets `core.hooksPath` to `.githooks`, creates `.local/`, keeps an existing denylist and otherwise creates an empty one. Then add your own private strings, one per line, before the first commit. Example (invented values):

```text
# one private string per line
Example Game Pro
com.example.examplegame
12345678-aaaa-bbbb-cccc-1234567890ab
ABCDE12345
dev@example.com
```

## What the guard checks

`Scripts/guard.sh [--staged | --range <rev-list args> | --tree | --text]` exits 0 when clean, 1 with one `<file>:<line>: <rule>` line per finding, and 2 when it cannot run (for example `gitleaks` is missing: it never passes silently). It never prints the matched text, and it hides a path that itself contains a denylisted string.

- `gitleaks` on the chosen scope.
- Forbidden paths, even when force-added: anything under `.local/`, `*.p8`, `*.p12`, `*.pem`, `*.key`, `*.keystore`, `*.jks`, `*.mobileprovision`, `*.provisionprofile`, `*.ipa`, `*.xcresult`, `*.xcarchive` and `*.dSYM` (and anything inside them), `AuthKey_*`, `*service-account*.json`, `*credentials*.json`, `GoogleService-Info.plist`, `google-services.json`, `Local.xcconfig`, `.env` and every `.env.*` file, and any `denylist*.txt`.
- Built-in content rules: PEM private key blocks, a JSON `private_key` with a value, the Google service-account marker, secret-key prefixes (`sk_` plus 20 or more letters and digits), RevenueCat and similar vendor keys, Google API keys, JWT-shaped tokens.
- The denylist, case-insensitive, over content, file names, commit messages and author identities.
- Exemptions live in `.guard-allowlist` (guard) and `.gitleaks.toml` (gitleaks). They are narrow. A `.guard-allowlist` entry names a rule, a path pattern and a line pattern anchored with `^` and `$`; a finding is dropped only when all three match. The `.gitleaks.toml` entries are each scoped to specific rules and, where one needs a path or a line pattern, they say so in their description. A real secret elsewhere in the same file is still caught.
- All output goes through one masking step: a file name that contains a denylisted string, or a Key ID in an `AuthKey_` name, is never printed, including in lines that come from gitleaks.
- Matching is case-insensitive in ASCII and, when the machine has a UTF-8 locale, for non-ASCII entries too, whatever locale the caller's environment has.

Scopes: `--staged` is the index (pre-commit), `--range` is every commit in a `git rev-list` argument such as `a..b` (pre-push; it also catches a secret that was added and removed again), `--tree` is every tracked file (CI), `--text` is text on stdin such as a commit message or a pull request body (findings read `text:<line>: <rule>`; like the other modes it fails without gitleaks or, outside CI, without a denylist). For the whole history including the root commit use `--range HEAD`.

**Run `Scripts/guard.sh --range HEAD && Scripts/guard.sh --tree` after you edit the denylist, and before making the repository public or pushing to a remote for the first time.** The pre-push hook only skips commits the destination remote already has (`--not --remotes=<that remote>`), so a commit already on one remote is scanned again when pushed to a new remote, but older commits are not rechecked against entries you add later on a remote that already holds them. The full-history command does that.

## Hooks

- `.githooks/pre-commit` runs `guard.sh --staged`.
- `.githooks/commit-msg` runs `guard.sh --text` on the commit message, so a private string in a message is refused before it enters history.
- `git rebase` and `git cherry-pick` do not run the `commit-msg` hook for the commits they replay or edit; the pre-push range check is the backstop for those messages.
- Tag messages and `git notes` are not checked by any hook: do not put private text there.
- `.githooks/pre-push` runs `guard.sh --range` for each pushed ref (skipping only what the destination remote already has) and refuses if `gitleaks` is not installed.
- CI runs gitleaks, `guard.sh --tree`, a range check and the guard tests. **CI does not have your denylist** (`CI=true` skips that check), so it is a backstop for keys and key files only. Nothing server-side can catch a private app name or id.
- `git commit --no-verify`, `git push --no-verify` or a changed `core.hooksPath` skip the local hooks. Do not use them. If a bypass was ever used, run `Scripts/guard.sh --range HEAD && Scripts/guard.sh --tree` locally before the next push, and always before making the repository public.

## Claude Code

`.claude/settings.json` is committed and holds no personal paths.

- **Read deny rules** stop the built-in Read, Grep and Glob tools from opening `.local/**`, key files, service-account JSON and `Config/Local.xcconfig`. Claude Code documents these rules as applying to its file tools and to a few shell commands it can analyse (`cat`, `head`, `tail`, `sed`, redirects), but not to shell commands in general (for example `grep -r` run from the directory, or a script that opens the file).
- **Shell hook** `Scripts/claude-hooks/pre-bash.sh` (a `PreToolUse` hook on `Bash`) therefore blocks any command that mentions `.local/`, a key-file name, a credential file or a Keychain secret read. It allows: existence checks (`test -s .local/denylist.txt`, `[ -f ... ]`), `mkdir -p .local`, `git check-ignore` on `.local` paths, and running `Scripts/guard.sh` or `Scripts/setup-dev.sh` (they name none of these paths). Home-level `~/.local` (pipx, uv) is not affected. A check chained with a read (`test -s .local/x && cat .local/x`) is blocked. Because it scans the command text, a command that only mentions these paths in a string (a commit message, a heredoc) is blocked too; write such text with the editor tools instead.
- It also blocks recursive reads and listings that sweep up the private folder (or print its file names, which can carry a Key ID) without naming it:
  - `grep -r`/`-R` over `.`, `*`, the project root or with no path (allowed with `--exclude-dir=.local` or over a subdirectory);
  - any `find` whose start path is, or may be, the project root or one of its parents: `.`, no path, the absolute root, `..`, `~`, `/`, a glob, a variable, or a relative path after a `cd` in the same command. This covers `find` inside `$(…)`, backticks, `for` loops, `bash -c '…'`, after `sudo`/`xargs`/`timeout`, and piped to `xargs`;
  - `ls -R`, `tree` and `du -a` over the root or with no path (a path counts only when it exists, so option values are not mistaken for paths);
  - `fd -I`/`--no-ignore`/`-u`, `ag -u`/`-U`/`--unrestricted`, `rg --no-ignore*`/`-u` (also in clusters such as `-iuu`);
  - `git status --ignored`, `git ls-files --ignored`/`-i`, `git ls-files --others`/`-o` without `--exclude-standard`, and `git clean` with `-x` or `-X` (it would delete the private folder; with `-n` it lists it);
  - `git grep --no-index`, `--untracked` and `--no-exclude-standard`;
  - `tar`/`zip`/`ditto`/`cp`/`rsync` of the root.

  Allowed: `git grep`, `rg` and `fd` with their defaults, `git ls-files` (tracked files), `git ls-files -o --exclude-standard`, any of the listings above on a named subdirectory that is neither the root nor the private folder, and **one exclusion form for `find` over the root**, written directly after the `.`: `find . -path ./.local -prune -o <expression>` (for example `find . -path ./.local -prune -o -name '*.swift' -print`). It is refused with `-depth`, `-d` or `-delete` (pruning has no effect there) or when another start path covers the root. Anything the hook cannot resolve from the command text is treated as the root. Remaining gaps: scripts that open files themselves, other interpreters (`python -c`), and deliberately obfuscated commands.
- **Text sent to GitHub** (`gh pr|issue|release create|edit|comment|review|merge|close` and `gh api`): the command text, plus any file it names with `--body-file`, `-F`, `--input` or `field=@file`, goes through `Scripts/guard.sh --text`; a denylist or secret hit blocks the call. A body read from stdin (`--body-file -`) is refused, because it cannot be checked. A `git commit` command's text goes through the same check, and the `commit-msg` git hook checks the final message.
  - Text built with command substitution (`--body "$(cat …)"`, backticks, a heredoc inside `$(…)`) is refused, because the hook cannot see what it expands to: write the text to a file and pass it with `--body-file` (or `-F`). A pull request or issue body that quotes guarded words (for example while explaining the guard) must be passed as a body file too.
  - `gh gist create`/`edit` is refused outright: gists are public text outside the guard; ask the owner.
- `git stash -a`/`--all` (and abbreviations) is refused like `git clean -x`: it moves ignored private files into a stash object and deletes them from disk. `git stash` and `git stash -u` are fine. Unquoted dot-file globs at the root (`.*`, `.*/*`, `.[!.]*`, `./.*`) are refused for `ls`, `cat`, `cp`, `head`, `tail`, `less`, `grep` and similar; `ack` and `zgrep -r` over the root are refused like `grep -r`; `git ls-files` abbreviations (`--oth`, `--ig`) count as `--others`/`--ignored`.
- Commit and push detection is deliberately simple and fails closed: if the command text contains the word `git` and, as words, `commit` or `push` anywhere (plain, in a subshell, a substitution, after `if`/`then`, after a wrapper such as `timeout`, or inside `bash -c "..."`), the whole text is treated as a commit or push. Bypass flags anywhere in it are refused (`--no-v*` abbreviations of `--no-verify`, short clusters with `n`, `core.hooksPath` overrides), and the guard runs. `git` is recognised as a bare word or as a path basename (`/usr/bin/git`, `./git`), and a word that contains quote characters is also checked with the quotes removed (`"-n"`, `--no-"verify"`). Words inside quoted commit messages are otherwise ignored unless git itself is inside quotes or a shell wrapper is present. If it blocks something harmless, run the plain `git commit ...` or `git push ...` on its own.
- The same hook runs `Scripts/guard.sh` before any `git commit` or `git push` and blocks on failure (a push is checked with the same `--not --remotes=<remote>` rule as the git hook; an unknown remote means the full history). It refuses `--no-verify`, any short-flag cluster containing `n` (`-n`, `-anm`) and `git commit -a`/`--all`, because the hook can only see the index as it is before git stages anything; the git pre-commit hook does see the final index. The hook needs `jq` and blocks every command if `jq` is missing or the input has no command.
- The hook checks every command in two independent passes and blocks if either one blocks:
  - The first pass reads the command left to right the way a shell does (quotes, escapes, `$( )`, backticks). It strips quotes from command words and options (`"grep"`, `'--others'`), and skips redirections and wrappers with their options, even when the wrapper is given by path (`sudo -u x`, `/usr/bin/env`, `nice -n 5`, `time -p`). It treats every source of `cp`, `mv`, `rsync` and `scp` as a source, but never an option's value. A copy or archive source taken from a variable or a substitution is refused.
  - The second pass is deliberately quote-blind. It deletes quotes and backslashes, drops redirections, splits on every separator, and runs the same checks on each piece.
  - So text that only mentions a blocked form, in a comment, a heredoc or a commit message, is blocked too. Write such text with a file tool, or pass it as a body file.
  - The hook fails closed: it blocks when `jq` or `awk` is missing, when the parser fails, and when the command is over 100 KB.
  - It catches ordinary mistakes; it is not a sandbox. These forms are known to pass:
    - a guarded word split across quotes or words;
    - a dot glob with a quoted part (`".l"*/*`), because the dot-glob rule runs in the first pass only;
    - here-strings or pipes into a shell;
    - paths held in variables, aliases, and command names built by substitution or with `${IFS}`.
  - Root dot globs (`.*`, `.[!.]*`) are refused for every command except `echo`/`printf` and the pattern of a search. Also refused: `diff -r` over the root, `git add -f`, negated excludes (`-x '!…'`), `gh secret set`, `gh variable set` and `gh release upload`. A copy or archive source starting with `..` that resolves to the project root or a parent of it is refused too.
- This is a guard against accidents, not a security boundary: a deliberately obfuscated command can evade it. The rule for assistants is simple: never read, print, copy or summarise anything under `.local/` or any key file; ask the owner to run the live test.

## The App Store Connect live test

`ASCLiveTests` reads a real account once: apps, versions and reviews. It is skipped unless `DUOSTORE_LIVE=1`, writes no file, and prints only counts and the raw version states the app does not map to a status (no name, id or review text).

It reads three generic-password items from the Keychain service `com.nothingfancylab.duostore.live-test`, with the accounts `issuerID`, `keyID` and `privateKey` (the text of the key file). The owner adds them in their own terminal, never through an assistant:

```sh
security add-generic-password -s com.nothingfancylab.duostore.live-test -a issuerID -w '<issuer id>'
security add-generic-password -s com.nothingfancylab.duostore.live-test -a keyID -w '<key id>'
security add-generic-password -s com.nothingfancylab.duostore.live-test -a privateKey -w "$(cat <path to the key file>)"
DUOSTORE_LIVE=1 swift test --package-path Packages/DuostoreKit --filter ASCLiveTests
```

macOS may ask for permission to read each item, and again after a rebuild, because the test binary is not signed. Remove the items with `security delete-generic-password -s com.nothingfancylab.duostore.live-test -a <account>` when done. Keep these commands out of a shell history that is shared or backed up.

## The Google Play live test

`GooglePlayLiveTests` reads a real Google Play account once: a token, one review of each package name, then the reviews of the last week. It follows the App Store Connect live test: skipped unless `DUOSTORE_LIVE=1`, it writes no file and prints only counts (no name, id or review text).

It reads two generic-password items from the same Keychain service, with the accounts `googlePlayKey` (the text of the service account's JSON key file) and `googlePlayPackages` (the package names, separated by spaces). The owner adds them in their own terminal, never through an assistant:

```sh
security add-generic-password -s com.nothingfancylab.duostore.live-test -a googlePlayKey -w "$(cat <path to the JSON key file>)"
security add-generic-password -s com.nothingfancylab.duostore.live-test -a googlePlayPackages -w '<package names>'
DUOSTORE_LIVE=1 swift test --package-path Packages/DuostoreKit --filter GooglePlayLiveTests
```

The same rules apply: remove the items when done, and the first live run is the owner's.

`theReportFilesShowTheirShape` also needs a third item, `googlePlayReports`: the address Play Console gives with "Copy Cloud Storage URI" (Download reports › Financial). It lists the earnings and estimated sales report files and reads the newest of each, then prints only their shape: file names with every digit as 9, the first bytes (to see the encoding), the column names, Google's own status words, and dates and amounts with every digit as 9. It prints no amount, id, name or file content, and a refused download prints one line instead of stopping.

```sh
security add-generic-password -s com.nothingfancylab.duostore.live-test -a googlePlayReports -w '<gs:// address>'
DUOSTORE_LIVE=1 swift test --package-path Packages/DuostoreKit --filter theReportFilesShowTheirShape 2>&1 | grep "live:"
```

The app itself uses a different service (`com.nothingfancylab.duostore.sources`), filled only by its connect form. An unsigned Debug build falls back to the file-based keychain, so a rebuilt app may ask again for access to its own item.

**The first live run is the owner's.** An assistant never enters, reads or prints the key, and does not run the live test. What the owner reports back from a live run (a count, an unmapped state, a sentence shown in the app) can be used; real app names, ids and review text stay in that conversation and never reach code, fixtures, commit messages or pull requests.

## MCP tokens and what an assistant reads

- An MCP access token is a credential. Never add it to the repository, paste it into an issue, a pull request, a message or a fixture. Create tokens in the app, copy them straight into the assistant's own configuration, and revoke them when done.
- What an assistant reads from a real account over MCP (apps, numbers, review text, replies) is real data: it stays out of history, fixtures, screenshots and pull requests, exactly like a captured response.
- The MCP server never runs against a real account in tests. Tests start their own server on sample data with a temporary state folder.

## If something real got committed

Stop. Do not push. If it is only local, amend or reset it. If it was pushed, treat the secret as burned: rotate it at the provider first, then clean history. Tell the owner.
