<p align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" width="128" height="128" alt="Duostore app icon">
</p>

<h1 align="center">Duostore</h1>

Duostore is a native macOS app that gives you one local dashboard for your App Store and Google Play metrics and reviews, with a local MCP server so your own tools can read the same data.

**Privacy promise:** no backend, no telemetry, no analytics. The app talks only to the services you connect. See [PRIVACY.md](PRIVACY.md).

**Status:** early preview. You can connect your own accounts: App Store Connect, Google Play, RevenueCat, Firebase Analytics and AdMob. There is no download yet; you build it from source (see [Install](#install)). What works and what is still missing is in the [Roadmap](#roadmap).

## What it looks like

![Overview on sample data: revenue, subscribers, downloads and rating tiles, items that need attention, and a pulse table with one row per app](docs/screenshots/overview.png)

![All reviews: reviews that need a reply from both stores, with filters by view, app and language](docs/screenshots/reviews.png)

![One app's detail page: store listings, conversion funnel, release health and traffic sources](docs/screenshots/product.png)

![The MCP screen on sample data: server state, the tools an assistant can use with their switches, connected clients and recent activity](docs/screenshots/mcp.png)

More screenshots: [Sources](docs/screenshots/sources.png) and [the command palette](docs/screenshots/palette.png). Every image shows invented apps and numbers from the sample data.

## Install

There is no ready-made download yet. For now:

1. Install Xcode 26 or later on macOS 26.
2. Follow [Build from source](#build-from-source) below.
3. Open the built app, or run it from Xcode.

A signed and notarized download on the Releases page is on the [Roadmap](#roadmap).

## Try it without connecting anything

The app has a Sample data mode with invented apps, numbers and reviews, so you can see every screen without an App Store Connect or Google Play account. On first launch, choose "Explore with sample data" on the Overview screen (it is also on Sources and in the connect sheet, `⌘N`). In a debug build you can also switch with Debug › Scenario › Sample. A "Sample data" label stays in the top bar while it is on, and nothing you do there reaches a store.

## Connect App Store Connect

This version reads App Store Connect. It writes only two things there, each only on your action: a reply to a review, when you send one, and an analytics report request, when you turn analytics reports on.

1. In App Store Connect, open Users and Access › Integrations › App Store Connect API and create a team key. A role that can read apps and reviews is enough to look; to reply to reviews from Duostore the role must be allowed to respond to them. Note the Issuer ID and the Key ID and download the `.p8` file (it can be downloaded once).
2. In Duostore, press `⌘N`, choose "Connect" next to App Store Connect, enter the two ids and choose the key file (or paste its text with the Paste button). The key's text is never shown. The form lists these steps and links to the pages. The vendor number identifies your account in Apple's sales reports; it is at the top left of App Store Connect › Payments and Financial Reports. Reading sales reports needs a key whose role is Admin, Finance or Sales.
3. Choose "Test and Connect". Duostore makes one read to check the key, saves it in this Mac's Keychain and starts the first sync. A refused key is not saved.

What syncs: your apps, the live version and any newer one in preparation or review for each platform, and the newest 500 reviews of each app with your replies. It also reads the daily sales reports of the last 62 days, one day at a time, and shows first-time downloads on the overview, in each app's row and in the app's funnel, and net revenue (Apple's proceeds after its commission, of paid downloads and purchases less refunds) on the overview, in each app's row and per country on the app's page (by Apple's report day, up to yesterday: a day's report arrives the next day). It syncs at launch, every 15 minutes while the app is open, and on `⌘R`. What was read is kept on this Mac in the app's own folder until you disconnect, so the screens show the last synced data at once at the next launch (the Sources row says "Cached" with the time of that sync until the new sync ends), and a report day or analytics file already read is not asked for again; sales report lines and analytics rows are kept for 400 days. PRIVACY.md lists exactly what is stored. Amounts are shown in one currency, chosen in Duostore › Settings (`⌘,`); it starts as your Mac's region currency when the European Central Bank publishes a rate for it, else US dollars. Every amount is converted with the bank's latest reference rates, fetched from `www.ecb.europa.eu` while a source is connected; every day of a range uses those latest rates, so the numbers are for information only. Proceeds in a currency the bank does not publish are left out and the Net revenue tile names them; until the first rates arrive it says "Waiting for exchange rates". Without a vendor number, Downloads and Net revenue say "Add your vendor number in Sources › App Store Connect › Edit…", and "Needs your attention" has a row whose "Add" button opens that form; with a key that may not read sales reports they say "This key cannot read sales reports" and which roles can (Admin, Finance or Sales). Apps and reviews still sync either way. The Sources row's note, and `list_sources` over MCP, say the same.

The average rating comes from Apple's public lookup (`https://itunes.apple.com/lookup`), since the App Store Connect API has none. Ratings are kept per storefront, so Duostore asks the storefronts where your apps sold most units in the last 62 days plus your Mac's region (12 at most; only your Mac's region without sales), one request per storefront with all your apps' ids, and weights each storefront by its number of ratings. It counts all versions. It is shown on the overview (weighted over the apps shown, with the number of ratings and storefronts), in each app's row and as the current value of "Average rating" in the app's release health. There is no history, so the tile has no change or trend and the previous version's rating is not available. Ratings are asked for after each sync while App Store Connect is connected, again 12 hours after a successful fetch; until the first answer the tile says "Waiting for ratings", and an app without ratings shows "—".

Page views, impressions and traffic sources come from Apple's analytics reports. Apple prepares them only after a report request exists in your account, so Duostore shows, on the app's funnel and traffic cards and on the Sources row, what they give and a "Turn On Analytics Reports…" button; "Needs your attention" has one row while an app has none. The button asks first and says what it writes: one ongoing report request in your App Store Connect account for each app that has none (you can see them in App Store Connect). It needs a key with the Admin role; another key gets "This key cannot turn on analytics reports. It needs the Admin role." Apple delivers the first data 1–2 days after the request; until then the cards say when it was requested (when that was from this Mac). Then each sync reads the daily files of the App Store Discovery and Engagement report that it has not read yet: the funnel's "Store page views" (with the share of them that became a first-time download), impressions (in the cards' "Data source" and over MCP) and the traffic card's page views per source type, such as App Store search or Web referrer. Apple keeps each file 35 days and has data only from the request on, so a range may be covered only in part; then only the covered days are counted and "Data source" says which. Apple leaves out rows from fewer than 5 users and adds a little noise, so small numbers are approximate. If Apple stops a request after its reports went unread for a long time, the cards say so and offer the button again. Reading them needs the Admin, Finance or Sales role. `get_app_metrics` and `list_sources` over MCP carry the same state and numbers, and the `request_analytics_reports` tool (off by default) does what the button does.

What this version does not give: subscribers (they come from RevenueCat; without it the tile says "Needs RevenueCat"), the funnel's trial and paid steps, revenue and ad spend per traffic source, crash data and the countries' "To paid" show "Not available from App Store Connect" (or "—"), and a review has no app version or language. A reply can be sent to a review that waits for one; it is posted publicly on the App Store and can take up to a day to show. A reply that is already there is changed in App Store Connect.

To add or change the vendor number later, open Sources and choose "Edit…" on the App Store Connect row. The form shows the Issuer ID and the Key ID and asks only for the vendor number; the key stays as it is and is not asked for. "Test and Save" makes one read with the new value, then replaces the Keychain item and syncs; if anything fails, the connection stays as it was. To use another key, disconnect and connect again.

To disconnect, open Sources and choose "Disconnect…" on the App Store Connect row. The key is removed from the Keychain, then the data Duostore stored for it on this Mac is deleted; nothing changes in App Store Connect. "Edit…" keeps the stored data. While a source is connected, File › Show My Data returns from the sample data to your own.

## Connect Google Play

This version reads the reviews of your Google Play apps. The only thing it writes there is a reply to a review, and only when you send one. It uses a Google Cloud service account and the Google Play Android Developer API.

1. In Google Cloud, create a service account in a project of yours (IAM & Admin › Service accounts).
2. Enable the Google Play Android Developer API for that project.
3. In Play Console › Users and permissions, invite the service account's email and give it "View app information" and, to reply from Duostore, "Reply to reviews" for your apps. A new invitation can take a while to apply.
4. In Google Cloud, add a JSON key to the service account and download it.
5. In Duostore, press `⌘N`, choose "Connect" next to Google Play, choose the JSON key file (or paste its text) and enter the package names of your apps, separated by commas or spaces (up to 20). Google has no call that lists a developer account's apps, so the names must be typed. The form lists these steps and links to the pages.
6. Choose "Test and Connect". Duostore asks Google for an access token, reads one review of each app to check the key and the package names, saves the key and the names in this Mac's Keychain and starts the first sync. A package name Google does not know for this account is refused by name, and nothing is saved.

What syncs: for each package name, the newest 500 reviews with your replies, with the star rating, the reviewer's name, the app version and the language of the reviewer's device when Google gives them. Google Play gives only reviews written or changed in the last week, so Duostore keeps the reviews it has read from the first sync on (a review that comes again is updated), the newest 500 per app; reviews from before the first sync are not shown. The Sources row and the reviews' data source note say so. It syncs with App Store Connect: at launch, every 15 minutes and on `⌘R`, and what was read is kept on this Mac until you disconnect, as for App Store Connect.

Google's reviews API gives no app name. When a package name is the bundle ID of an App Store Connect app (case ignored), the two are one app: it is shown once, with the App Store app's name, colour and pin, on both stores, and its Google Play reviews are listed under it; the store filter still splits them, and a reply still goes to the store the review came from. Disconnecting either source leaves the other's apps on their own. Any other Google Play app is named after the title on its public store page (`https://play.google.com/store/apps/details?id=<package>&hl=en`), read once after a sync until it is found; the request carries only the package name, and while the title cannot be read the app shows its package name.

What this version does not give: version status, downloads, revenue, ratings, crash data and the review's country are not read from Google Play; numbers show "Not available from Google Play". A reply can be sent to a review that waits for one, up to 350 characters; it is posted publicly on Google Play. A reply that is already there is changed in Play Console.

To add or remove apps later, open Sources and choose "Edit…" on the Google Play row and change the package names; the key stays as it is. "Test and Save" reads one review of each app, then replaces the Keychain item and syncs; if anything fails, the connection stays as it was.

To disconnect, open Sources and choose "Disconnect…" on the Google Play row. The key and the package names are removed from the Keychain, then the data Duostore stored for it on this Mac is deleted; nothing changes in Google Play. To stop all access, delete the key or the service account in Google Cloud.

## Connect RevenueCat

This version reads the overview of one RevenueCat project with a secret API key of RevenueCat's REST API v2. It only reads: nothing is ever written to RevenueCat.

1. In the RevenueCat dashboard, open your project and go to Project settings › API keys.
2. Choose "+ New secret API key", give it a name (for example "Duostore") and choose version V2.
3. Give it read-only permissions: `charts_metrics:overview:read` (Charts & Metrics) and `project_configuration:projects:read` (Project Configuration). Nothing else is needed.
4. Copy the key; it starts with `sk_`.
5. In Duostore, press `⌘N`, choose "Connect" next to RevenueCat and paste the key into "Secret API key". It is typed in a secure field and never shown. Leave "Project ID" empty: Duostore finds the key's project. Only if the key can read more than one project, the form asks for the project's ID (it starts with `proj`; RevenueCat › Project settings › General). The form lists these steps and links to the pages.
6. Choose "Test and Connect". Duostore finds the project, reads its overview once to check the key, saves the key (and the project ID, if you entered one) in this Mac's Keychain and starts the first sync. A refused key is not saved.

What syncs: RevenueCat's overview metrics for the project, as RevenueCat last computed them: active subscriptions, active trials, MRR (the monthly recurring revenue of active paid subscriptions) and revenue of the last 28 days (RevenueCat's gross revenue: before store fees and taxes). The overview's "Active subscribers" tile shows the active subscriptions, with the active trials and the MRR under it; its "Data source" names the project and shows the MRR, the 28-day revenue and when RevenueCat computed them. Amounts are asked for in US dollars and converted to your display currency with the same exchange rates as other amounts. It syncs with the stores, and what was read is kept on this Mac until you disconnect, as for App Store Connect. `get_overview` over MCP returns the same figures in `data.subscriptions`.

What this version does not give: RevenueCat's overview gives these figures for the whole project, not per app or store, and only as they are now; Duostore does not read RevenueCat's charts (which have per-day series) in this version. So the tile has no change or trend, the store filter and the date range do not apply to it, App Store "Net revenue" stays as it is, and each app's funnel keeps "Trial starts" and "Paid" empty, saying "Not available from RevenueCat".

To change the project later, choose "Edit…" on the RevenueCat row; the key stays as it is. To use another key, disconnect and connect again. "Disconnect…" removes the key from the Keychain, then the data Duostore stored for it on this Mac; nothing changes in RevenueCat. To stop all access, revoke the key in RevenueCat › Project settings › API keys.

## Connect Firebase Analytics

Firebase sends its analytics to a Google Analytics property. This version reads that property's users with a Google Cloud service account, the Google Analytics Data API and the Google Analytics Admin API. It only reads: nothing is ever written to Google.

1. In Google Cloud, choose a service account of a project of yours (IAM & Admin › Service accounts), or create one. The one you made for Google Play works too.
2. In the same project, enable the Google Analytics Data API and the Google Analytics Admin API.
3. In Firebase, open Project settings › Integrations › Google Analytics to see which property the project is linked to.
4. In Google Analytics, open Admin › Access Management under Property, add the service account's email (it ends in `iam.gserviceaccount.com`) and give it the Viewer role.
5. Copy the Property ID from Admin › Property settings. It is a number such as `123456789`, not the measurement ID that starts with `G-`.
6. If you have no JSON key for the service account yet, add one in Google Cloud on its Keys tab and download it.
7. In Duostore, press `⌘N`, choose "Connect" next to Firebase Analytics, choose the JSON key file (or paste its text) and enter the Property ID. The form lists these steps and links to the pages. Choose "Test and Connect": Duostore reads yesterday's active users once to check the key and the property, saves both in this Mac's Keychain and starts the first sync. A refused key is not saved.

What syncs: per data stream and day, for the last 62 days ending yesterday, the active users, new users and sessions; per app version, the active users of the last 7 days; and the property's data streams with their bundle IDs and package names. Days are the property's own reporting days. Days read once are kept and not asked for again, except the newest 3, which Google Analytics can still change. A stream is matched to a connected app by its bundle ID (App Store apps, from App Store Connect) or its package name (Google Play apps). For a matched app, the product page's release health shows "Adoption", the share of the last 7 days' active users on the current and the previous version, and its "Data source" shows the active users a day on average over the date range, with new users and sessions. The product page also has a "Usage" card with one row per matched stream (an app on both stores has an iOS and an Android row; the store filter picks) showing the active users a day on average, new users and sessions; streams are not added up, since a person can use both. `get_overview` over MCP returns every stream in `data.usage`, and `get_app_metrics` the matched stream in `data.usage` and the card's rows in `data.usageStreams`.

What this version does not give: there is no Active users tile on the overview, and active users are never added up across days. Without App Store Connect or Google Play connected, no stream is matched to an app. Google Play apps have no version in this version, so their adoption shows "Not available from Firebase Analytics". If the Admin API is not enabled (or the account may not list the streams), the sync still works but the numbers stay for the whole property, and the Sources row says so. Retention and where users came from are not read. Crash data (Firebase Crashlytics) has no public API, so it is not available in this version.

To change the property later, choose "Edit…" on the Firebase Analytics row; the key stays as it is. "Disconnect…" removes the key and the Property ID from the Keychain, then the data Duostore stored for it on this Mac; nothing changes in Google. To stop all access, remove the service account from the property in Google Analytics or delete its key in Google Cloud.

## Connect AdMob

The AdMob API reads reports only for a person who signs in with Google, so Duostore connects AdMob through an OAuth client of your own and a sign-in in your browser. It asks only for the read-only scope `admob.readonly`: nothing is ever written to AdMob or Google.

1. In Google Cloud, create a project or pick one of yours. The one you use for Google Play or Firebase works too.
2. In that project, enable the AdMob API.
3. Set up the OAuth consent screen with the user type (audience) External. Either publish it, or keep it in Testing and add your own Google account as a test user. In Testing, Google signs Duostore out after 7 days: the AdMob row then says "Google signed Duostore out of AdMob. Connect it again." and you connect it again.
4. On the Clients page, choose Create client (Create credentials › OAuth client ID), pick the application type "Desktop app", name it (for example "Duostore") and create it.
5. In Duostore, press `⌘N`, choose "Connect" next to AdMob and paste the client's Client ID (it ends in `.apps.googleusercontent.com`) and Client secret. Leave the Publisher ID empty unless your Google account can see more than one AdMob account. The form lists these steps and links to the pages.
6. Choose "Sign In with Google…". Your browser opens Google's consent page; sign in with the account that can see your AdMob account and allow read access. The browser then shows "You can close this window and return to Duostore." Meanwhile the form says "Finish signing in in your browser…"; Cancel stops waiting, and after 5 minutes it stops by itself. Duostore then reads your AdMob accounts once, saves the client and the sign-in in this Mac's Keychain and starts the first sync. If the sign-in can see several AdMob accounts, the form asks for the Publisher ID (AdMob › Settings › Account).

What syncs: per AdMob app and day, for the last 62 days ending yesterday in the account's reporting time zone, the estimated earnings and impressions, and the account's apps with the App Store ID or package name each is linked to. Days read once are kept and not asked for again, except the newest 3, whose estimates can still change. Earnings are converted to the display currency with the same rates as revenue. The Net revenue tile adds "+ <amount> ads (estimated)" to its note and an "Ad revenue" line to its "Data source", but never adds ad earnings into its value. An AdMob app is matched to a connected app by its App Store ID (App Store Connect) or package name (Google Play); a matched app's funnel "Data source" shows its estimate, and AdMob apps without a match count only in the overview's estimate, which says how many there are. `get_overview` over MCP returns every AdMob app in `data.ads`, and `get_app_metrics` the matched app's estimate in `data.ads`.

What this version does not give: RPM, eCPM, requests and clicks are not read, mediation is not read, and the estimates are not AdMob's final, paid earnings.

To change the publisher ID later, choose "Edit…" on the AdMob row; the sign-in stays as it is. To use another client or Google account, disconnect and connect again. "Disconnect…" removes the client and the sign-in from the Keychain, then the data Duostore stored for it on this Mac; nothing changes in AdMob. To stop all access, remove Duostore's client from your Google account at [myaccount.google.com/permissions](https://myaccount.google.com/permissions), or delete the client in Google Cloud.

## Use Duostore from an assistant

Duostore runs an MCP server on this Mac, so an assistant such as Claude Code or Cursor can read your apps, numbers and reviews. It is off until you turn it on.

1. Open the MCP screen (`⇧⌘M`) and choose "Turn on". The address is `http://127.0.0.1:<port>/mcp`, with a port from 8765 to 8775. Only programs on this Mac can reach it, and only while the app is open.
2. Add it to your client by address: under "Add by address", choose your client and copy what it shows. For Claude Code that is `claude mcp add --transport http duostore <address>`; for Codex, `codex mcp add duostore --url <address>` and then `codex mcp login duostore`; for Claude Desktop, an entry for `claude_desktop_config.json` that runs the `mcp-remote` bridge (it needs Node.js); "Other" gives the address alone. The client opens your browser on a Duostore page that waits, Duostore comes to the front and asks "Allow this client?" with the name the client gives itself. Choose "Allow" only for a client you just added yourself. The client then gets its own tokens and renews them; it shows under "Connected clients" as "Signed in". If the server moves to another port, the client signs in again.
3. Or with a token, for a client that cannot sign in this way: choose "+ New token", name the assistant, choose your client and copy the set-up text. VS Code and Cursor connect this way, because their sign-in returns to an address that is not on this Mac, which Duostore refuses. The token is shown once and only a fingerprint of it is kept. For Claude Code the line is `claude mcp add --transport http duostore <address> --header "Authorization: Bearer <token>"`; the sheet also gives the text for Codex, Claude Desktop, VS Code, Cursor and any other client, and says where it goes.
4. Revoke a token or a signed-in client on the same screen and the assistant is refused at its next request.

What the tools do: `list_sources`, `list_apps`, `get_overview`, `get_app_metrics`, `list_reviews` and `list_saved_replies` read; `reply_to_review` replies to a review and is off by default (switching it on asks you to confirm; with a store connected it posts the reply publicly on that store in your name); `request_analytics_reports` turns on Apple's analytics reports, as the app's button does, and is off by default too (it creates report requests in App Store Connect). Every tool has its own switch on the MCP screen, and recent calls are listed there with the name of the client that made them.

Documentation gate: an assistant must call `read_doc` for a tool and pass the `docHash` it returns on every call to that tool, so it has read how the tool works first. A call without the current `docHash` is refused with a one-sentence error that says what to read.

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

## Roadmap

Works today:

- **App Store Connect:** apps, version status, reviews and replies, downloads and net revenue from sales reports, ratings from Apple's public lookup, and page views and traffic sources from Apple's analytics reports.
- **Google Play:** reviews and replies.
- **RevenueCat:** active subscriptions, trials, MRR and revenue for the project.
- **Firebase Analytics:** active users, new users and sessions per data stream, and version adoption.
- **AdMob:** estimated ad earnings and impressions, shown beside net revenue.
- **The app:** one display currency for every amount, an app that is on both stores shown once, sample data to try every screen, and everything kept on this Mac between launches.
- **MCP:** a local server with the same data as the screens, clients added by address with a sign-in you allow in the app, static tokens, a switch per tool, and replies to reviews (off by default).

Not built yet:

- **A download:** a signed and notarized build on the Releases page, and updates from inside the app.
- **Google Play:** version status, downloads, revenue and ratings.
- **Apple Search Ads and Google Ads:** ad spend, installs and conversions.
- **Crashes:** Firebase Crashlytics has no public API, so crash data waits for another source.
- **Running in the background:** the MCP server and sync work only while the app is open.

## Build from source

```sh
brew install xcodegen swiftformat swiftlint gitleaks
xcodegen generate
xcodebuild -project Duostore.xcodeproj -scheme Duostore -configuration Debug -destination 'platform=macOS' build
```

Requires Xcode 26 or later and macOS 26. See [CONTRIBUTING.md](CONTRIBUTING.md) for the full list of checks, and for how to regenerate the app icon (`swift Scripts/make-icon.swift App/Assets.xcassets/AppIcon.appiconset`) and these screenshots.

## Licence and trademarks

Licensed under the [Apache License 2.0](LICENSE). The name "Duostore" and its icon are not covered by that licence; see [TRADEMARKS.md](TRADEMARKS.md).
