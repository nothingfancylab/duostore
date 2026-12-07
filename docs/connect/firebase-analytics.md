# Connect Firebase Analytics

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

[Back to the README](../../README.md)
