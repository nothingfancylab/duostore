#!/bin/bash
# One-time developer setup: enables the git hooks and creates the private .local/ folder.
set -eu
top="$(git rev-parse --show-toplevel)"
cd "$top"
git config core.hooksPath .githooks
chmod +x .githooks/pre-commit .githooks/commit-msg .githooks/pre-push Scripts/guard.sh
mkdir -p .local
if ! command -v gitleaks >/dev/null 2>&1; then
    echo "warning: gitleaks is not installed; commits will be refused until you run: brew install gitleaks"
fi
if [ -s .local/denylist.txt ]; then
    echo "Kept your existing .local/denylist.txt."
else
    : > .local/denylist.txt
    echo "Created an empty .local/denylist.txt."
fi
cat <<'MSG'

Git hooks enabled (core.hooksPath = .githooks).

Before your first commit, fill .local/denylist.txt with one private string per line:
real app names, bundle and package identifiers, Issuer ID, Key IDs, vendor number,
RevenueCat project id, Firebase project and property ids, service account emails,
personal emails. The file is gitignored and never leaves this machine.
Commits are refused while it is missing or empty. Details: docs/development/real-accounts.md
MSG
