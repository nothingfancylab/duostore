# Release checklist

Steps for the maintainer before the repository goes public and before each release.

## Before making the repository public

- [ ] Turn on private vulnerability reporting (Settings → Code security → Private vulnerability reporting). `SECURITY.md`, `CODE_OF_CONDUCT.md` and the issue template point people at the Security tab → Report a vulnerability; the form does not exist until this is on.
- [ ] Turn on secret scanning and push protection.
- [ ] Run `Scripts/guard.sh --range HEAD && Scripts/guard.sh --tree` with the full denylist.
- [ ] Check that `PRIVACY.md` and `SECURITY.md` still describe what the app does (preview: connects to nothing, stores no credentials).

## Before each release

- [ ] CI is green, including the `ReleaseAppStore` build.
- [ ] Regenerate the README screenshots from the `sample` scenario (`Scripts/export-screenshots.sh`, which also strips image metadata).
- [ ] Update `CHANGELOG.md`.
