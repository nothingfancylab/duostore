---
name: verify
description: Run the full verification set (package tests, project generation, build, lint, UI-import check, guard) and report each result. Use before claiming work is done or before committing.
---

# Verify

Run each command from the repository root and report pass or fail for each one, with the relevant output lines when something fails. Do not stop at the first failure; run them all.

1. `swift test --package-path Packages/DuostoreKit`
2. `xcodegen generate`
3. `xcodebuild -project Duostore.xcodeproj -scheme Duostore -configuration Debug -destination 'platform=macOS' build`, then the same with `-configuration ReleaseAppStore CODE_SIGN_IDENTITY=-`
4. `swiftformat --lint . && swiftlint --strict`
5. `Scripts/check-no-ui-imports.sh`
6. `Scripts/guard.sh --tree`
7. `bash Scripts/tests/guard-test.sh && bash Scripts/tests/claude-hook-test.sh`
8. `gitleaks detect --no-banner --redact`

Finish with a table of the eight results. If the guard reports a finding, show only the `<file>:<line>: <rule>` line it prints, never the content of that line, and do not open anything under `.local/`.
