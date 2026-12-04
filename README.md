<p align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" width="128" height="128" alt="Duostore app icon">
</p>

<h1 align="center">Duostore</h1>

Duostore is a native macOS app that gives you one local dashboard for your App Store and Google Play metrics and reviews, with a local MCP server so your own tools can read the same data.

**Privacy promise:** no backend, no telemetry, no analytics. The app talks only to the services you connect. See [PRIVACY.md](PRIVACY.md).

**Status:** early preview. The interface runs on sample data; connecting stores and the MCP server are not built yet.

## What it looks like

![Overview on sample data: revenue, subscribers, downloads and rating tiles, items that need attention, and a pulse table with one row per app](docs/screenshots/overview.png)

![All reviews: reviews that need a reply from both stores, with filters by view, app and language](docs/screenshots/reviews.png)

![One app's detail page: store listings, conversion funnel, release health and traffic sources](docs/screenshots/product.png)

![The MCP screen (interface preview): server state, the tools an assistant can use with their switches, connected clients and recent activity](docs/screenshots/mcp.png)

The MCP screen is an interface preview: the server is not built yet.

More screenshots: [Sources](docs/screenshots/sources.png) and [the command palette](docs/screenshots/palette.png). Every image shows invented apps and numbers from the sample data.

## Try it without connecting anything

The app has a Sample data mode with invented apps, numbers and reviews, so you can see every screen without an App Store Connect or Google Play account. On first launch, choose "Explore with sample data" on the Overview screen (it is also on Sources and in the connect sheet, `⌘N`). In a debug build you can also switch with Debug › Scenario › Sample. A "Sample data" label stays in the top bar while it is on, and nothing you do there reaches a store.

## Keyboard shortcuts

| Key | Action |
|---|---|
| `1` | Overview |
| `2` | All reviews |
| `R` | Reply to the first review (on All reviews) |
| `⇧A` | Show App Store only |
| `⇧G` | Show Google Play only |
| `D` | Change the time range (7D, 30D, This month) |
| `⌘K` | Command palette |
| `⇧⌘M` | MCP settings |
| `⌘N` | Connect platform |
| `⌘R` | Refresh all sources |
| `⌘↵` | Send a reply |
| `esc` | Close the palette, a sheet or a popover |

Single-letter keys do nothing while you are typing in a text field.

## Build from source

```sh
brew install xcodegen swiftformat swiftlint gitleaks
xcodegen generate
xcodebuild -project Duostore.xcodeproj -scheme Duostore -configuration Debug -destination 'platform=macOS' build
```

Requires Xcode 26 or later and macOS 26. See [CONTRIBUTING.md](CONTRIBUTING.md) for the full list of checks, and for how to regenerate the app icon (`swift Scripts/make-icon.swift App/Assets.xcassets/AppIcon.appiconset`) and these screenshots.

## Licence and trademarks

Licensed under the [Apache License 2.0](LICENSE). The name "Duostore" and its icon are not covered by that licence; see [TRADEMARKS.md](TRADEMARKS.md).
