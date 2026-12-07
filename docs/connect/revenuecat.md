# Connect RevenueCat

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

[Back to the README](../../README.md)
