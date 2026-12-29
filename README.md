<p align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" width="112" height="112" alt="Duostore app icon">
</p>

<h1 align="center">Duostore</h1>

<p align="center">
  <b>App Store and Google Play in one native Mac dashboard.</b><br>
  Metrics, reviews and replies, with a local MCP server for your assistant.<br>
  Nothing leaves your Mac.
</p>

<p align="center">
  <a href="https://github.com/nothingfancylab/duostore/actions/workflows/ci.yml"><img src="https://github.com/nothingfancylab/duostore/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-000000?logo=apple&logoColor=white" alt="macOS 26 or later">
  <img src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white" alt="Swift 6">
  <img src="https://img.shields.io/badge/MCP-local%20server-A3E635" alt="Local MCP server">
  <img src="https://img.shields.io/badge/telemetry-none-34D399" alt="No telemetry">
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-Apache%202.0-blue" alt="Apache 2.0 licence"></a>
</p>

<p align="center">
  <a href="#-what-you-get">What you get</a> ·
  <a href="#-screens">Screens</a> ·
  <a href="#-get-started">Get started</a> ·
  <a href="#-talk-to-it-from-your-assistant">MCP</a> ·
  <a href="#-roadmap">Roadmap</a>
</p>

<p align="center">
  <img src="docs/screenshots/overview.png" alt="Overview on sample data: revenue, subscribers, downloads and rating tiles, items that need attention, and a pulse table with one row per app">
</p>

> [!NOTE]
> **Early preview.** Everything below works on your own accounts today, but there is no download yet: you [build it from source](#build-from-source). Every screenshot shows invented apps and numbers from the sample data.

## ✦ What you get

<table>
  <tr>
    <td width="33%" valign="top">
      <h3>📊 One dashboard</h3>
      Revenue, subscribers, downloads and rating for every app on both stores, in one currency. An app that is on both stores is shown once.
    </td>
    <td width="33%" valign="top">
      <h3>💬 Every review, one inbox</h3>
      Reviews from the App Store and Google Play with filters, translations and saved replies. Reply from the app; it goes straight to the store.
    </td>
    <td width="33%" valign="top">
      <h3>🤖 Ready for your assistant</h3>
      A local MCP server gives Claude Code, Codex, Cursor and others the same data as the screens. Every tool has its own switch.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <h3>🔒 Local by design</h3>
      No backend, no telemetry, no analytics. Keys stay in your Keychain; the app talks only to the services you connect. See <a href="PRIVACY.md">PRIVACY.md</a>.
    </td>
    <td valign="top">
      <h3>⚡ Native, in the menu bar</h3>
      SwiftUI on macOS 26. The main numbers are one click away, and it keeps syncing every 15 minutes after you close the window. <code>⌘K</code> jumps anywhere.
    </td>
    <td valign="top">
      <h3>🧪 Try it in a minute</h3>
      Sample data mode shows every screen with invented apps, so you can look around before you connect anything.
    </td>
  </tr>
</table>

### Sources

| Source | What it brings | Set-up |
|---|---|---|
| **App Store Connect** | Apps, version status, reviews and replies, downloads, net revenue, ratings, page views and traffic sources | [Guide](docs/connect/app-store-connect.md) |
| **Google Play** | Reviews and replies, earnings; installs, ratings, crash counts, crash rates and ANR rates over MCP | [Guide](docs/connect/google-play.md) |
| **RevenueCat** | Active subscriptions, trials, MRR, 28-day revenue; each day's values and the revenue in a range over MCP | [Guide](docs/connect/revenuecat.md) |
| **Firebase Analytics** | Active users, new users and sessions per stream, version adoption; retention, crash-free users, revenue and events over MCP | [Guide](docs/connect/firebase-analytics.md) |
| **AdMob** | Estimated ad earnings, impressions, clicks and ad requests, by country, ad unit and format over MCP | [Guide](docs/connect/admob.md) |

## ✦ Screens

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/reviews.png" alt="All reviews: reviews that need a reply from both stores, with filters by view, app and language"><p align="center"><b>All reviews</b> · both stores, one reply box</p></td>
    <td width="50%"><img src="docs/screenshots/product.png" alt="One app's detail page: store listings, conversion funnel, release health and traffic sources"><p align="center"><b>App detail</b> · funnel, release health, traffic</p></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/mcp.png" alt="The MCP screen on sample data: server state, the tools an assistant can use with their switches, connected clients and recent activity"><p align="center"><b>MCP</b> · tools, clients, activity</p></td>
    <td><img src="docs/screenshots/sources.png" alt="Sources: every account the numbers come from, grouped as stores, revenue and ads, and analytics, with when each last synced"><p align="center"><b>Sources</b> · every account and its last sync</p></td>
  </tr>
</table>

<p align="center"><a href="docs/screenshots/palette.png">The command palette (<code>⌘K</code>)</a></p>

## ✦ How it works

```mermaid
flowchart LR
  S["App Store Connect<br/>Google Play · RevenueCat<br/>Firebase · AdMob"]
  subgraph Mac["Your Mac"]
    direction LR
    D["Duostore"]
    K[("Keychain")]
    L[("Local data")]
    M["MCP server<br/>127.0.0.1"]
    K --- D --- L
    D --> M
  end
  A["Your assistant"]
  S -- "read · replies you send" --> D
  A -- "sign-in you allow" --> M
```

Duostore reads from the services you connect and writes only what you ask for: a reply to a review, or Apple's analytics report request. There is no Duostore server in between.

## ✦ Get started

### Try it without connecting anything

On first launch, choose **Explore with sample data** on the Overview screen (it is also on Sources and in the connect sheet, `⌘N`). In a debug build you can also switch with Debug › Scenario › Sample. A "Sample data" label stays in the top bar while it is on, and nothing you do there reaches a store.

### Build from source

```sh
brew install xcodegen swiftformat swiftlint gitleaks
xcodegen generate
xcodebuild -project Duostore.xcodeproj -scheme Duostore -configuration Debug -destination 'platform=macOS' build
```

Requires Xcode 26 or later and macOS 26. Open the built app, or run it from Xcode. See [CONTRIBUTING.md](CONTRIBUTING.md) for the full list of checks, and for how to regenerate the app icon (`swift Scripts/make-icon.swift App/Assets.xcassets/AppIcon.appiconset`) and these screenshots.

### Connect your accounts

Press `⌘N` and choose **Connect** next to a source. Each form lists its steps and links to the right pages; the [guides](#sources) above say the same, with what syncs and what is not read. To change a connection later, use **Edit…** on its Sources row; **Disconnect…** removes the key from the Keychain and deletes what Duostore stored for it.

## ✦ Talk to it from your assistant

1. Open the MCP screen (`⇧⌘M`) and choose **Turn on**. It listens on `http://127.0.0.1:<port>/mcp`, only for this Mac, while Duostore runs: in its window or in the menu bar after the window is closed.
2. Under **Add by address**, pick your client and copy what it shows. For Claude Code:

   ```sh
   claude mcp add --transport http duostore http://127.0.0.1:8765/mcp
   ```

3. Your client opens the browser, Duostore asks **Allow this client?**, and you choose **Allow**. VS Code and Cursor connect with a token instead (**+ New token**).

| Tool | Does |
|---|---|
| `list_sources`, `list_apps` | Sources and apps, with sync and release state |
| `get_overview`, `get_app_metrics` | The overview's numbers, and one app's funnel, health, traffic and countries |
| `get_source_report` | One source's own figures, per app or stream, never combined with another source |
| `sync_now` | Syncs every connected source now and lists them; changes nothing in any account |
| `list_reviews`, `list_saved_replies` | Reviews by app, store, stars and reply state, and the saved replies |
| `reply_to_review` | Posts a reply to the store. **Off by default** |
| `request_analytics_reports` | Turns on Apple's analytics reports. **Off by default** |

An assistant must read a tool's documentation (`read_doc`) before it may call it. The full guide, with Codex, Claude Desktop, VS Code and Cursor, is in [docs/connect/mcp.md](docs/connect/mcp.md).

### Menu bar

Closing the window does not quit Duostore. It keeps running in the menu bar, so the MCP server and the sync keep running. The Dock icon shows only while the window is open. Click the menu bar icon for a panel with the filter and range it uses, the sync time and a refresh button, then Net revenue, Downloads, Average rating and Reviews to reply as tiles, each with its change against the previous period and a small chart where there is one. Below them are one "Needs attention" row with the count, which opens the first item, and the MCP state with its client count. The icon shows a dot when something needs attention. **Open Duostore** brings the window back and **Settings…** opens Settings. To quit, choose **Quit** in the panel or press `⌘Q`. **Launch at login** is in Settings and is off by default; when it is on, Duostore starts in the menu bar without a window when you log in.

## ✦ Roadmap

| ✅ Works today | 🔜 Not built yet |
|---|---|
| App Store Connect: apps, version status, reviews and replies, downloads, net revenue, ratings, page views and traffic sources | A signed and notarized download on the Releases page, and updates from inside the app |
| Google Play: reviews and replies, earnings in net revenue; installs, ratings, crash counts, crash rates and ANR rates over MCP | Google Play version status, and its installs and ratings on the screens |
| RevenueCat: subscriptions, trials, MRR and revenue; their daily values over MCP | Apple Search Ads and Google Ads: ad spend, installs and conversions |
| Firebase Analytics: active users, new users, sessions and version adoption; retention, crash-free users, revenue and events over MCP | Crash reports: Firebase Crashlytics has no public API, so the crashes themselves wait for another source |
| AdMob: estimated ad earnings beside net revenue | |
| One display currency, an app on both stores shown once, sample data, everything kept on this Mac | |
| MCP: same data as the screens, sign-in you allow, tokens, a switch per tool, replies (off by default) | |

<details>
<summary><b>⌨️ Keyboard shortcuts</b></summary>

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

</details>

## Licence and trademarks

Licensed under the [Apache License 2.0](LICENSE). The name "Duostore" and its icon are not covered by that licence; see [TRADEMARKS.md](TRADEMARKS.md).

<p align="center"><sub>Made by Nothing Fancy Lab · Native macOS · No servers, no tracking</sub></p>
