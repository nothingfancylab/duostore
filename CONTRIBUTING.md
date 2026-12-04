# Contributing to Duostore

Thanks for helping. Duostore is a native macOS app (SwiftUI) with a local MCP server.

## First time after cloning

Run `Scripts/setup-dev.sh` once after cloning. It enables the git hooks that stop secrets and private identifiers from being committed. Read [docs/development/real-accounts.md](docs/development/real-accounts.md) before working with real store accounts.

## Build from source

You need Xcode 26 or later, plus `xcodegen`, `swiftformat`, `swiftlint` and `gitleaks` (`brew install xcodegen swiftformat swiftlint gitleaks`). Run these from the repository root:

```sh
swift test --package-path Packages/DuostoreKit
xcodegen generate
xcodebuild -project Duostore.xcodeproj -scheme Duostore -configuration Debug -destination 'platform=macOS' build
swiftformat --lint . && swiftlint --strict
```

The Xcode project is generated and gitignored; `project.yml` is the source of truth. Signing defaults to "Sign to Run Locally", so no team is needed. To use your own team, copy `Config/Local.example.xcconfig` to `Config/Local.xcconfig`.

## Sample data mode

You do not need App Store Connect or Google Play accounts to work on Duostore. The app has a Sample data mode backed by the `DuostoreDemo` module.

## App icon and screenshots

The icon is drawn in code. To change it, edit the colours or shapes in `Scripts/make-icon.swift`, then run:

```sh
swift Scripts/make-icon.swift App/Assets.xcassets/AppIcon.appiconset
```

It writes every size of the macOS icon set and its `Contents.json`, and writes the same bytes each time on the same macOS version.

The screenshots in `docs/screenshots/` come only from the UI test `testWalkthroughSample`, which runs the app on sample data with a frozen clock at a 1440 × 850 window and attaches one image of the window per screen. Produce them on a Mac whose display has a visible area of at least 1440 × 850, in two commands:

```sh
TEST_RUNNER_DUOSTORE_SCREENSHOTS=1 xcodebuild -project Duostore.xcodeproj -scheme Duostore \
  -destination 'platform=macOS' -resultBundlePath .build/walkthrough.xcresult \
  -only-testing:DuostoreUITests/WalkthroughTests/testWalkthroughSample test
Scripts/export-screenshots.sh .build/walkthrough.xcresult .build/screenshots
```

`TEST_RUNNER_DUOSTORE_SCREENSHOTS=1` sets `DUOSTORE_SCREENSHOTS=1` in the test, which then fails with a clear message if the window cannot be 1440 × 850. The export script writes `overview.png`, `reviews.png`, `product.png`, `sources.png`, `mcp.png` and `palette.png`. The test opens the window with the debug launch argument `-windowSize 1440x850`; the other launch arguments (`-scenario`, `-frozenNow`, `-gallery`) are listed in `App/Shell/LaunchOptions.swift`.

CI runs the same test on a 1024 × 768 display, smaller than the app's 1100 × 752 minimum window, so its `ui-screenshots` artifact (kept 7 days) is cut off and is for review only, never for the README.

Copy each image over the file with the same name in `docs/screenshots/`. Look at every image before committing it. Never replace them with screenshots taken by hand.

## Sign-off (DCO)

Sign every commit with `git commit -s`. This adds a `Signed-off-by` line certifying the [Developer Certificate of Origin](https://developercertificate.org/).

## Never commit keys

Do not commit API keys, `.p8` or `.p12` files, service-account JSON, tokens or `.env` files. CI runs gitleaks and `Scripts/guard.sh` on every change. See [docs/development/real-accounts.md](docs/development/real-accounts.md).

## How to add a source

This section arrives with the sync engine.
