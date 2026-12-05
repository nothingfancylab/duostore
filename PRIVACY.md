# Privacy

**This preview connects to no service.** It shows invented sample data only: it sends no request to any service, stores no account and reads no store data.

The optional MCP server is off by default. When you turn it on it listens on this Mac only (`127.0.0.1`), answers only requests that carry a token you created, and keeps its settings (a fingerprint of each token, the tool switches and the port) in the app's own folder. Its activity list is kept in memory and is gone when the app quits.

From the first release:

- There is no Duostore backend.
- There is no telemetry and no analytics.
- The app talks only to the services you connect, and, in the GitHub build once it exists, the update feed. The services the first release can read are the ones the Sources screen lists: App Store Connect, Google Play, RevenueCat, AdMob and Firebase Analytics.
- Your data stays on your Mac.

You can verify this by reading the code: it is all in this repository, and the app's sandbox entitlements (`App/Duostore.entitlements`) allow outgoing network connections, and incoming ones for the MCP server, which listens on this Mac only.
