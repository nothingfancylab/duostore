# Connect AdMob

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

[Back to the README](../../README.md)
