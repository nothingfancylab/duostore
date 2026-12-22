# Privacy

**This preview connects to nothing until you connect a source.** On sample data it sends no request to any service, stores no account and reads no store data.

When you connect App Store Connect:

- Duostore reads your apps, their versions and version status, and customer reviews with your replies. It also reads your daily sales reports (units and proceeds per app, country and day) to count downloads and net revenue. Where an analytics report request already exists for an app, it reads Apple's analytics reports for that app (impressions, and store page views with their source and page types, per day) to show page views and traffic; it never creates one during a sync.
- Duostore writes two things to App Store Connect, each only on your action: a reply to a review, when you send one or an assistant you allowed does; and an ongoing analytics report request for each app that has none, when you press "Turn On Analytics Reports…" and confirm, or an assistant you allowed calls `request_analytics_reports`. A report request makes Apple prepare those reports every day; you can see it in App Store Connect.
- Requests about your account go from this Mac to Apple's App Store Connect API (`api.appstoreconnect.apple.com`), signed with your key. The analytics report files themselves are downloaded from the short-lived address Apple returns for each file; that request carries no key or token, only the address Apple gave.
- To show amounts in the currency you choose in Settings, Duostore also fetches the European Central Bank's public reference rates from `www.ecb.europa.eu`, only while a source is connected: once, then again 12 hours after a successful fetch (a failed one is tried again at the next sync). It is a plain request for a public file: no key, token or detail about you, your apps or your account is sent. The rates and the time they were fetched are kept with the stored data described below, so a relaunch does not fetch them again within the 12 hours.
- To show your apps' average App Store rating, Duostore also asks Apple's public lookup at `itunes.apple.com`, only while App Store Connect is connected: once, then again 12 hours after a successful fetch (a failed one is tried again at the next sync). Each request carries your apps' public App Store ids and one two-letter country code (the countries where your apps sell most, and your Mac's region), and nothing else: no key, token or detail about you or your account. The ratings and the time they were fetched are kept with the stored App Store Connect data and are deleted when you disconnect.
- What is read is kept on this Mac, so the screens show it at once at the next launch and a sync asks only for what is missing: see "Data stored on this Mac" below.
- The key (Issuer ID, Key ID, the private key and the vendor number) is stored in this Mac's Keychain, for this device only and not synced to iCloud. Disconnecting removes it.
- The key file you choose is read once through the system file dialog; the app has no other access to your files.

When you connect Google Play:

- Duostore reads the reviews, with your replies, of the apps whose package names you enter. Google gives only the reviews written or changed in the last week; Duostore keeps the ones it has read from the first sync on (the newest 500 per app). The only thing it writes there is a reply to a review, when you send one or an assistant you allowed does.
- To get an access token, Duostore sends a short assertion signed with your service account's key to Google's token endpoint (`oauth2.googleapis.com`, or the googleapis.com address in your key file). It carries the service account's email, the scope `https://www.googleapis.com/auth/androidpublisher` and the time; the key itself never leaves this Mac. The token is kept in memory only, for at most an hour.
- Requests with that token go from this Mac to the Google Play Developer API (`androidpublisher.googleapis.com`) only. They carry the package names you entered and, for a reply, the review's id and your text.
- Google's API gives no app name, so for an app that is not also one of your App Store Connect apps Duostore reads the title from the app's public store page at `play.google.com`, after a sync and only until the title is found. The request carries only the package name (public for any app on Google Play) and the language `en`: no key, token or detail about you or your account. The title is kept with the stored Google Play data.
- What is read is kept on this Mac, as for App Store Connect.
- The key file's email, private key and token address, and the package names, are stored in this Mac's Keychain, for this device only and not synced to iCloud. Disconnecting removes them. The key file you choose is read once through the system file dialog.

When you connect RevenueCat:

- Duostore reads the overview metrics of one RevenueCat project: active subscriptions, active trials, MRR and the revenue of the last 28 days, with the time RevenueCat computed them. Without a project ID it first reads the list of projects the key can see (at most two, to tell whether there is only one). It never writes anything to RevenueCat.
- Requests go from this Mac to RevenueCat's REST API v2 (`api.revenuecat.com`) only, with your secret API key in the `Authorization` header. They carry the project ID and the currency asked for (US dollars), and nothing about your apps, your store accounts or you.
- What is read is kept on this Mac, as for the stores.
- The secret API key and the project ID, when you entered one, are stored in this Mac's Keychain, for this device only and not synced to iCloud. The key is typed or pasted in a secure field and never shown again. Disconnecting removes them.

When you connect Firebase Analytics:

- Duostore reads, from the Google Analytics property your Firebase project sends its data to, the active users, new users and sessions per data stream and day for the last 62 days, the active users per app version over the last 7 days, and the property's list of data streams (their names, platforms, iOS bundle IDs and Android package names), so a stream can be matched to an app you connected. It never writes anything to Google.
- It gets an access token from Google's token endpoint (`oauth2.googleapis.com`, or the googleapis.com address in your key file) as for Google Play, with the scope `https://www.googleapis.com/auth/analytics.readonly`.
- Requests go from this Mac to the Google Analytics Data API (`analyticsdata.googleapis.com`) and the Google Analytics Admin API (`analyticsadmin.googleapis.com`) only, with that token. They carry the Property ID and the dates, dimensions and metrics asked for, and nothing about your apps, your store accounts or you.
- What is read is kept on this Mac, as for the stores. The figures are counts Google Analytics already aggregated; no user-level data is read.
- The key file's email, private key and token address, and the Property ID, are stored in this Mac's Keychain, for this device only and not synced to iCloud. Disconnecting removes them.

When you connect AdMob:

- You sign in with Google in your own browser, on Google's page at `accounts.google.com`; Duostore never sees your password. It asks only for the read-only scope `https://www.googleapis.com/auth/admob.readonly`.
- While you sign in, Duostore listens on this Mac only (`127.0.0.1`, on a port the system picks) for the one answer Google sends back through your browser, then stops listening; it also stops after 5 minutes or when you choose Cancel.
- It exchanges that answer (with a one-time PKCE verifier) at Google's token endpoint (`oauth2.googleapis.com`) for a refresh token, and later gets short-lived access tokens there with it. Access tokens are kept in memory only.
- Duostore reads, from `admob.googleapis.com`, the AdMob accounts your sign-in can see (publisher ID, currency and reporting time zone), the account's apps (their AdMob IDs, names, platforms and the App Store ID or package name each is linked to), the estimated earnings and impressions per app and day for the last 62 days, the same per country and per ad unit and ad format with clicks, ad requests and matched requests, and the account's ad units (their AdMob IDs, names, formats and the app each belongs to). It never writes anything to AdMob or Google.
- The OAuth client's Client ID and Client secret, the refresh token and the Publisher ID, when you entered one, are stored in this Mac's Keychain, for this device only and not synced to iCloud. The client secret is typed in a secure field and never shown again. Disconnecting removes them. To revoke Duostore's access at Google too, remove it at [myaccount.google.com/permissions](https://myaccount.google.com/permissions).

Data stored on this Mac:

- For each connected source, Duostore keeps one file in its own folder inside its sandbox container (`~/Library/Containers/com.nothingfancylab.duostore/Data/Library/Application Support/Duostore/`): `source-appStoreConnect.json`, `source-googlePlay.json`, `source-revenueCat.json`, `source-adMob.json` and `source-firebaseAnalytics.json`.
- A file holds what was read from that source and nothing else: the apps (names, ids or package names, bundle IDs, versions and their status), the reviews with your replies and the replies sent from this Mac, the sales report lines and the analytics report rows read in the last 400 days, the analytics state of each app, RevenueCat's overview metrics with the project's ID and name, Firebase Analytics' users per stream, day and version with the streams' names, bundle IDs and package names, AdMob's estimated earnings and impressions per app and day, also per country and per ad unit and format with clicks and requests, with the account's currency and time zone, the apps' AdMob app IDs, names and store IDs and the ad units' IDs, names and formats (AdMob's app and ad unit IDs contain your publisher number), the time of the last good sync, and the exchange rates and (for App Store Connect) the ratings with the time they were fetched. It never holds a key, a token, the Issuer ID, the Key ID, the vendor number, the service account's email, the Google Analytics Property ID, the RevenueCat key, the AdMob client ID, client secret or refresh token, or anything else from the Keychain item (a RevenueCat project ID you entered is kept with RevenueCat's metrics, since they belong to it).
- The files can be read only by your user account (permissions 0600, in a 0700 folder) and are left out of Time Machine backups. They are not encrypted beyond what your Mac's disk encryption (FileVault) gives.
- They stay until you disconnect: "Disconnect…" on the Sources screen removes the key from the Keychain first, then deletes that source's file. "Edit…" keeps it. If the app finds a file for a source whose key is no longer in the Keychain, it deletes it at launch. A file it cannot read is deleted, never shown.
- Sample data, screenshots and the app's own tests never read or write these files.

The optional MCP server is off by default. When you turn it on it listens on this Mac only (`127.0.0.1`), answers only requests that carry a token you created or one a client got after you allowed it to sign in, and keeps its settings (a fingerprint of each token, the tool switches, the port, and for a signed-in client its name, id and return addresses on this Mac) in the app's own folder. Signing in opens a page served by Duostore itself on this Mac in your browser; nothing is sent elsewhere. Its activity list is kept in memory and is gone when the app quits.

From the first release:

- There is no Duostore backend.
- There is no telemetry and no analytics.
- The app talks only to the services you connect, the European Central Bank's public exchange rates while a source is connected, Apple's public app lookup while App Store Connect is connected, the short-lived download addresses Apple returns for your analytics report files once you turned them on, Google's token endpoint while Google Play, Firebase Analytics or AdMob is connected, and, in the GitHub build once it exists, the update feed. The services this version can read are App Store Connect, Google Play, RevenueCat, AdMob and Firebase Analytics. Connecting AdMob opens Google's sign-in page in your browser; the app itself does not load it.
- Your data stays on your Mac.

You can verify this by reading the code: it is all in this repository, and the app's sandbox entitlements (`App/Duostore.entitlements`) allow outgoing network connections, reading a file you choose, and incoming connections for the MCP server and the AdMob sign-in, which listen on this Mac only.
