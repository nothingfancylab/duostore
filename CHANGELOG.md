# Changelog

All notable changes to this project are documented here. The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- Repository scaffold, Swift package, app target and CI.
- The app window: a sidebar with pinned apps, a top bar with store and time-range filters, and a sync button.
- Overview: revenue, subscribers, downloads and rating, the items that need your attention, a pulse table with one row per app, and the reviews waiting for a reply.
- All reviews: reviews from both stores with filters by view, app and language, translations, saved replies and an inline reply composer.
- A detail page per app: store listings, conversion funnel, release health, traffic sources, countries and recent reviews.
- Sources: every account the numbers come from and when it last synced.
- A local MCP server: turn it on from the MCP screen, create and revoke access tokens, switch each tool on or off and see recent calls. It listens on this Mac only and is off by default.
- A command palette (`⌘K`) to jump to an app, a review or an action, and keyboard shortcuts for navigation, filters and replies.
- Connect App Store Connect with an API key: your apps, their version status and their reviews, synced at launch, every 15 minutes and on `⌘R`. The key is kept in the Keychain, the data on this Mac in the app's own folder, and "Disconnect…" on the Sources screen removes both. Values this source does not give say "Not available".
- Reply to App Store reviews that wait for one, from the app and, once you turn the tool on, from an assistant over MCP.
- App Store downloads from the daily sales reports: the connect form asks for your vendor number and shows first-time downloads on the overview, per app and in each app's funnel, also over MCP.
- App Store net revenue from the same sales reports, on the overview, per app and per country, also over MCP. Amounts are shown in one currency you choose in Settings (`⌘,`), converted with the European Central Bank's latest public reference rates.
- App Store average rating from Apple's public lookup, weighted by rating count over the storefronts where your apps sell most and your Mac's region: on the overview, per app and in each app's release health, also over MCP. `get_overview` also returns the display currency and the day of the exchange rates in use.
- Connect Google Play with a service-account key and the package names of your apps: their reviews from the last week, kept from the first sync on, with your replies, next to the App Store ones, also over MCP. Reply to Google Play reviews that wait for one, up to 350 characters. Google Play apps show no version status, and numbers say "Not available from Google Play".
- Edit a connection without choosing the key again: "Edit…" on a Sources row changes the App Store Connect vendor number or the Google Play package names, after one test read. Without a vendor number, the Downloads and Net revenue tiles and a "Needs your attention" row say where to add it, and the row opens the form. The connect forms link to every page their steps mention and say what each field is for; `list_sources` over MCP carries the same notes.
- App Store page views, impressions and traffic sources from Apple's analytics reports, read where a report request exists: the funnel's "Store page views" and its share that became downloads, impressions, and page views per source type on the traffic card, also over MCP. "Turn On Analytics Reports…" on those cards and on the Sources row creates the report requests after a confirmation (Admin role; first data after 1–2 days), and so does the `request_analytics_reports` tool, off by default.
- What each source gave is kept on this Mac between launches: the screens show the last synced data at once, marked cached until the sync ends; report days and analytics files already read (up to 400 days) are not asked for again, and exchange rates and ratings are not fetched again within 12 hours. Disconnecting deletes the source's stored data.
- Connect RevenueCat with a read-only secret API key (version 2): the project's active subscriptions on the overview's "Active subscribers" tile, with active trials, MRR and the last 28 days' revenue beside it, converted to the display currency, also over MCP (`get_overview`'s `data.subscriptions`). RevenueCat gives these for the whole project, so they are not split per app; the project is found from the key, or entered when the key reads several. Duostore writes nothing to RevenueCat. Without it, the tile says "Needs RevenueCat".
- Connect Firebase Analytics with a service-account key and the Google Analytics Property ID: active users, new users and sessions per app stream and day, and the share of the last 7 days' users on each app version. A stream is matched to a connected app by bundle ID or package name; a matched app's release health shows "Adoption" and its active users, and MCP returns every stream (`get_overview`'s and `get_app_metrics`' `data.usage`). Read-only. Firebase Crashlytics now says that crash data has no public API and is not available in this version, instead of offering to connect it. With your own data, the AdMob row says it cannot be connected in this version (its API needs a Google sign-in in the browser) instead of offering a Connect button.
- Sample data mode, so every screen can be explored without connecting a store.
- The app icon and an About window.
