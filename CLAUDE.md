# Duostore

Native macOS app (SwiftUI) that shows App Store and Google Play metrics and reviews from a local database.
It also runs a local MCP server so assistants can query the same data. Everything stays on the Mac.
`project.yml` (XcodeGen) is the source of truth for the app target; `Packages/DuostoreKit` holds all logic.

## Verify

Run from the repository root:

```sh
swift test --package-path Packages/DuostoreKit
xcodegen generate
xcodebuild -project Duostore.xcodeproj -scheme Duostore -configuration Debug -destination 'platform=macOS' build
swiftformat --lint . && swiftlint --strict
Scripts/check-no-ui-imports.sh
Scripts/guard.sh --tree
bash Scripts/tests/guard-test.sh && bash Scripts/tests/claude-hook-test.sh
```

The `verify` skill runs all of these. After cloning, run `Scripts/setup-dev.sh` once.

## Rules

- The package (`DuostoreKit`) never imports SwiftUI or AppKit.
- This repository is or will be public: no personal names, emails, real app names or account ids in code, comments, commit messages, issues or pull requests. "Nothing Fancy Lab" and the handle `nothingfancylab` are fine.
- Never read, print, copy or summarise anything under `.local/` or any key file (`.p8`, `.pem`, service-account JSON, `Local.xcconfig`). Ask the owner to run a live test instead of handling its credentials. A hook blocks shell commands that try (including commands whose text merely mentions `.local/`, so do not put that path in commit messages or heredocs); do not look for ways around it.
- `.local/` is the one private folder (gitignored). Real keys, exports, screenshots or notes about real apps may exist only there. Real keys normally live in the Keychain only.
- `.local/denylist.txt` holds private strings, one per line. `Scripts/guard.sh` fails if any tracked or staged content contains one. Never commit, print or edit it.
- Fixtures are written by hand with invented values. A response captured from a real account is never committed, even edited.
- Live tests run only with `DUOSTORE_LIVE=1`, read credentials from the Keychain or `.local/`, never run in CI, and never write captured responses outside `.local/`.
- Screenshots in the repository come only from the UI test in the `sample` scenario.
- Logs never contain a credential, a token or a response body from a real account; `os.Logger` interpolations of anything from a source default to `.private`.
- To search the repository use `git grep` or `rg` (both skip ignored files such as the private folder); to list files use `git ls-files`. Over the repository root never use `grep -r`, `find` (with `-exec`, piped to `xargs`, in `$(…)` or a loop, or plain), `ls -R`, `tree`, `du -a`, `fd -I`/`-u`, `ag -u`, `rg --no-ignore`/`-u`, `git status --ignored`, `git ls-files --others` without `--exclude-standard`, or `git clean -x`/`-X`; and never `git grep --no-index`, `--untracked` or `--no-exclude-standard` (they read ignored files). Name a subdirectory instead, or start a `find` over the root with the one allowed exclusion: `find . -path ./.local -prune -o …`. Stage files by name (`git add <files>`), not `git commit -a`.
- Commit messages and text sent to GitHub (`gh pr|issue|release create|edit|comment|review`, `gh api`) are checked with `Scripts/guard.sh --text` by the `commit-msg` hook and the Claude shell hook.
- Never bypass the guard (`--no-verify`, changing the hooks path). Before pushing, `Scripts/guard.sh --range` must be clean.

Full detail: `docs/development/real-accounts.md`.

## Commits

Sign off every commit (`git commit -s`, DCO). Use conventional prefixes: `feat:`, `fix:`, `chore:`, `docs:`, `test:`, `refactor:`, `ci:`. Keep the subject under 72 characters.
