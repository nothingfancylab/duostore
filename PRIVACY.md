# Privacy

**This preview connects to nothing.** It shows invented sample data only: it sends no request to any service, stores no account and reads no store data.

From the first release:

- There is no Duostore backend.
- There is no telemetry and no analytics.
- The app talks only to the services you connect, and, in the GitHub build once it exists, the update feed. The services the first release can read are the ones the Sources screen lists: App Store Connect, Google Play, RevenueCat, AdMob and Firebase Analytics.
- Your data stays on your Mac.

You can verify this by reading the code: it is all in this repository, and the app's sandbox entitlements (`App/Duostore.entitlements`) allow outgoing network connections only.
