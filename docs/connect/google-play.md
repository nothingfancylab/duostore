# Connect Google Play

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

[Back to the README](../../README.md)
