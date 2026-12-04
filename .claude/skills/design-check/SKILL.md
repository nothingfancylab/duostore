---
name: design-check
description: Launch a UI scenario with a frozen clock, capture a screenshot and compare it with the matching reference in .design-reference/, listing differences in layout, colour, type and copy. Use when checking that a screen matches the design.
---

# Design check

1. Pick the scenario the user named (default `sample`). Only the `sample` scenario may be used: it shows invented data. Never use a screenshot of a real account.
2. Launch the app with the scenario and a frozen clock, for example `-scenario sample -frozenNow 2026-01-15T09:00:00Z`, and capture a screenshot of the window to a scratch path outside the repository (for example under the system temp directory).
3. Find the matching file in `.design-reference/` (it is gitignored; it is the owner's local reference material). If none matches, say so and stop.
4. Read both images and list the differences under four headings: layout (positions, spacing, sizes), colour, type (family, size, weight) and copy (every differing string).
5. Report concrete differences only, each with the screen region it is in. End with a one-line verdict: matches, minor differences, or major differences.

Do not commit the screenshot. Screenshots that belong in the repository are produced only by the UI test in the `sample` scenario.
