# Connect Google Play

This version reads the reviews and the crash and ANR rates of your Google Play apps and, if you enter a reports address, their earnings, installs, ratings and crash counts. The only thing it writes there is a reply to a review, and only when you send one. It uses a Google Cloud service account, the Google Play Android Developer API, for the crash and ANR rates the Google Play Developer Reporting API and, for what needs the reports address, the report files Google keeps for your developer account in Cloud Storage.

1. In Google Cloud, create a service account in a project of yours (IAM & Admin › Service accounts).
2. Enable the Google Play Android Developer API for that project.
3. To see crash and ANR rates, also enable the [Google Play Developer Reporting API](https://console.cloud.google.com/apis/library/playdeveloperreporting.googleapis.com) for that project. It is only for these rates; nothing else stops without it.
4. In Play Console › Users and permissions, invite the service account's email and give it "View app information" for all apps (under Account permissions; Google gives the installs, ratings and crash files only then) and, to reply from Duostore, "Reply to reviews" for your apps. A new invitation can take a while to apply.
5. In Google Cloud, add a JSON key to the service account and download it.
6. In Duostore, press `⌘N`, choose "Connect" next to Google Play, choose the JSON key file (or paste its text) and enter the package names of your apps, separated by commas or spaces (up to 20). Google has no call that lists a developer account's apps, so the names must be typed. The form lists these steps and links to the pages.
7. Choose "Test and Connect". Duostore asks Google for an access token, reads one review of each app to check the key and the package names, saves the key and the names in this Mac's Keychain and starts the first sync. A package name Google does not know for this account is refused by name, and nothing is saved.

What syncs: for each package name, the newest 500 reviews with your replies, with the star rating, the reviewer's name, the app version and the language of the reviewer's device when Google gives them. Google Play gives only reviews written or changed in the last week, so Duostore keeps the reviews it has read from the first sync on (a review that comes again is updated), the newest 500 per app; reviews from before the first sync are not shown. The Sources row and the reviews' data source note say so. It syncs with App Store Connect: at launch, every 15 minutes and on `⌘R`, and what was read is kept on this Mac until you disconnect, as for App Store Connect.

Google's reviews API gives no app name. When a package name is the bundle ID of an App Store Connect app (case ignored), the two are one app: it is shown once, with the App Store app's name, colour and pin, on both stores, and its Google Play reviews are listed under it; the store filter still splits them, and a reply still goes to the store the review came from. Disconnecting either source leaves the other's apps on their own. Any other Google Play app is named after the title on its public store page (`https://play.google.com/store/apps/details?id=<package>&hl=en`), read once after a sync until it is found; the request carries only the package name, and while the title cannot be read the app shows its package name.

## Earnings

Google Play writes your earnings into report files in a Cloud Storage bucket of your developer account. To read them:

1. In Play Console › Users and permissions, open the service account and, under Account permissions, turn on "View financial data, orders, and cancellation survey responses". Google can take up to a day to apply it.
2. In Play Console › Download reports › Financial, choose "Copy Cloud Storage URI" next to Estimated sales reports. It starts with `gs://pubsite_prod_`.
3. In Duostore, open Sources, choose "Edit…" on the Google Play row and paste it into "Reports address" (or paste it when you connect). "Test and Save" lists the report files to check the address and the permission; it does not read them.

What syncs: Google's monthly earnings reports of the last two months or so, and its estimated sales reports for the days after the newest earnings report, for the package names you entered. Earnings are what Google pays: charges less its service fee, the taxes it withholds and refunds. Net revenue adds them for the days the earnings reports cover; a month's report arrives early in the next month. For the days after, the Net revenue tile shows "+ Google Play ≈ amount before fees" on its own line: the item prices before tax and Google's fee, never added into the value. A joined app's Google Play money counts under its App Store app. If Google does not yet let the service account read the files, reviews still sync and "Needs your attention" says what to change. Leave the field empty to read only reviews and crash and ANR rates.

## Installs, ratings and crash counts

They come from other files in the same bucket, so they need the reports address above and "View app information" for all apps. Do step 1 above too, even if you want only installs: "Test and Save" lists the earnings files, so Duostore saves a reports address only with the financial permission. Only an assistant sees them, over MCP (`get_source_report` with source `googlePlay`); the app's screens do not show them yet.

What syncs: for the package names you entered, the last 31 days of installs, uninstalls, user installs and active devices per country and app version, the average rating overall and per country, and crashes and ANRs per app version. Google posts these files 3 to 7 days late, and not every app through the same day, so the newest days are missing and never shown as zero. The split by app version is for one app at a time. A file is downloaded again only when Google changed it. If Google refuses the files or Duostore cannot read them, earnings and reviews still sync and the Sources row says what to change. An app without a file, or without an overall rating in the files, shows "not available", never zero.

## Crash and ANR rates

They come from the Google Play Developer Reporting API, not from the report files, so they need no reports address: only step 3 of the first list and "View app information" for the app. Only an assistant sees them, over MCP (`get_source_report` with source `googlePlay`).

What syncs: for each package name you entered, the share of users who noticed a crash or an ANR ("app not responding"), per day and over 28 days, for the last 31 days Google has. Rates cannot be added up, so each app has its own and there is no total. Google can leave out one or both rates of an app with too few users; they then show "not available", never zero. "Test and Connect" does not check this API. If it is not enabled, or Duostore cannot read an app's rates, everything else still syncs and the Sources row says why. The whole Google Play sync stops until the next try when this Mac is offline or Google limits requests.

What this version does not give: version status, single crash reports and the review's country are not read from Google Play. The screens show no Google Play downloads or ratings: those numbers say "Not available from Google Play". Payouts, holds and account notices are not read either: Google has no call for them. A reply can be sent to a review that waits for one, up to 350 characters; it is posted publicly on Google Play. A reply that is already there is changed in Play Console.

To add or remove apps later, open Sources and choose "Edit…" on the Google Play row and change the package names or the reports address; the key stays as it is. "Test and Save" reads one review of each app, then replaces the Keychain item and syncs; if anything fails, the connection stays as it was.

To disconnect, open Sources and choose "Disconnect…" on the Google Play row. The key and the package names are removed from the Keychain, then the data Duostore stored for it on this Mac is deleted; nothing changes in Google Play. To stop all access, delete the key or the service account in Google Cloud.

[Back to the README](../../README.md)
