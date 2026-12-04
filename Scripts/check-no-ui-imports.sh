#!/bin/sh
# Fails if any DuostoreKit source imports a UI framework.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
hits="$(grep -rlE '^[[:space:]]*(@[A-Za-z_]+[[:space:]]+)*import[[:space:]]+(SwiftUI|AppKit)\b' "$root/Packages/DuostoreKit/Sources" 2>/dev/null)"
if [ -n "$hits" ]; then
    echo "UI framework import found in DuostoreKit sources:"
    echo "$hits"
    exit 1
fi
echo "OK: no SwiftUI or AppKit imports in DuostoreKit sources."
