# Privacy

**This preview connects to nothing until you connect a source.** On sample data it sends no request to any service, stores no account and reads no store data.

When you connect App Store Connect:

- Duostore reads your apps, their versions and version status, and customer reviews with your replies. It also reads your daily sales reports (units and proceeds per app, country and day) to count downloads and net revenue. Where an analytics report request already exists for an app, it reads Apple's analytics reports for that app (impressions, store page views and their source types, per day) to show page views and traffic; it never creates one during a sync.
- Duostore writes two things to App Store Connect, each only on your action: a reply to a review, when you send one or an assistant you allowed does; and an ongoing analytics report request for each app that has none, when you press "Turn On Analytics Reports…" and confirm, or an assistant you allowed calls `request_analytics_reports`. A report request makes Apple prepare those reports every day; you can see it in App Store Connect.
- Requests about your account go from this Mac to Apple's App Store Connect API (`api.appstoreconnect.apple.com`), signed with your key. The analytics report files themselves are downloaded from the short-lived address Apple returns for each file; that request carries no key or token, only the address Apple gave.
- To show amounts in the currency you choose in Settings, Duostore also fetches the European Central Bank's public reference rates from `www.ecb.europa.eu`, only while a store is connected: once, then again 12 hours after a successful fetch (a failed one is tried again at the next sync). It is a plain request for a public file: no key, token or detail about you, your apps or your account is sent. The rates and the time they were fetched are kept with the stored data described below, so a relaunch does not fetch them again within the 12 hours.
- To show your apps' average App Store rating, Duostore also asks Apple's public lookup at `itunes.apple.com`, only while App Store Connect is connected: once, then again 12 hours after a successful fetch (a failed one is tried again at the next sync). Each request carries your apps' public App Store ids and one two-letter country code (the countries where your apps sell most, and your Mac's region), and nothing else: no key, token or detail about you or your account. The ratings and the time they were fetched are kept with the stored App Store Connect data and are deleted when you disconnect.
- What is read is kept on this Mac, so the screens show it at once at the next launch and a sync asks only for what is missing: see "Data stored on this Mac" below.
- The key (Issuer ID, Key ID, the private key and the vendor number) is stored in this Mac's Keychain, for this device only and not synced to iCloud. Disconnecting removes it.
- The key file you choose is read once through the system file dialog; the app has no other access to your files.

When you connect Google Play:

- Duostore reads the reviews, with your replies, of the apps whose package names you enter. Google gives only the reviews written or changed in the last week; Duostore keeps the ones it has read from the first sync on (the newest 500 per app). The only thing it writes there is a reply to a review, when you send one or an assistant you allowed does.
- To get an access token, Duostore sends a short assertion signed with your service account's key to Google's token endpoint (`oauth2.googleapis.com`, or the googleapis.com address in your key file). It carries the service account's email, the scope `https://www.googleapis.com/auth/androidpublisher` and the time; the key itself never leaves this Mac. The token is kept in memory only, for at most an hour.
- Requests about your apps go from this Mac to the Google Play Developer API (`androidpublisher.googleapis.com`) only, with that token. They carry the package names you entered and, for a reply, the review's id and your text.
- What is read is kept on this Mac, as for App Store Connect.
- The key file's email, private key and token address, and the package names, are stored in this Mac's Keychain, for this device only and not synced to iCloud. Disconnecting removes them. The key file you choose is read once through the system file dialog.

Data stored on this Mac:

- For each connected store, Duostore keeps one file in its own folder inside its sandbox container (`~/Library/Containers/com.nothingfancylab.duostore/Data/Library/Application Support/Duostore/`): `source-appStoreConnect.json` and `source-googlePlay.json`.
- A file holds what was read from that store and nothing else: the apps (names, ids or package names, versions and their status), the reviews with your replies and the replies sent from this Mac, the sales report lines and the analytics report rows read in the last 400 days, the analytics state of each app, the time of the last good sync, and the exchange rates and (for App Store Connect) the ratings with the time they were fetched. It never holds a key, a token, the Issuer ID, the Key ID, the vendor number, the service account's email or anything else from the Keychain item.
- The files can be read only by your user account (permissions 0600, in a 0700 folder) and are left out of Time Machine backups. They are not encrypted beyond what your Mac's disk encryption (FileVault) gives.
- They stay until you disconnect: "Disconnect…" on the Sources screen removes the key from the Keychain first, then deletes that store's file. "Edit…" keeps it. If the app finds a file for a store whose key is no longer in the Keychain, it deletes it at launch. A file it cannot read is deleted, never shown.
- Sample data, screenshots and the app's own tests never read or write these files.

The optional MCP server is off by default. When you turn it on it listens on this Mac only (`127.0.0.1`), answers only requests that carry a token you created, and keeps its settings (a fingerprint of each token, the tool switches and the port) in the app's own folder. Its activity list is kept in memory and is gone when the app quits.

From the first release:

- There is no Duostore backend.
- There is no telemetry and no analytics.
- The app talks only to the services you connect, the European Central Bank's public exchange rates while a store is connected, Apple's public app lookup while App Store Connect is connected, the short-lived download addresses Apple returns for your analytics report files once you turned them on, Google's token endpoint while Google Play is connected, and, in the GitHub build once it exists, the update feed. The services the first release can read are the ones the Sources screen lists: App Store Connect, Google Play, RevenueCat, AdMob and Firebase Analytics.
- Your data stays on your Mac.

You can verify this by reading the code: it is all in this repository, and the app's sandbox entitlements (`App/Duostore.entitlements`) allow outgoing network connections, reading a file you choose, and incoming connections for the MCP server, which listens on this Mac only.
