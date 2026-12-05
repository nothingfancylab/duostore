# Security policy

Report vulnerabilities privately: use the repository's Security tab → Report a vulnerability. Please do not open a public issue.

Scope note: Duostore stores store credentials only in the macOS Keychain; any path that writes them elsewhere, including the stored snapshots described below, is in scope.

There is no bug bounty.

## Store keys

- An App Store Connect key is saved only after one read with it succeeded, as a Keychain item for this device only (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, not synced).
- The key's text is never shown, logged or put in the accessibility tree; the connect form drops it after every attempt, successful or not.
- Requests are signed with a short-lived token and go to `api.appstoreconnect.apple.com`. All of them read, except two writes made only on the person's action: the one that posts a reply to a review (sent once, never retried, and only for a review that has no reply yet), and the one that creates an ongoing analytics report request for an app (only after "Turn On Analytics Reports…" and a confirmation that says what is written, or the `request_analytics_reports` tool once switched on; sent once per app that has no running request, never retried; Apple's "already exists" answer counts as done). A sync never creates a report request.
- Analytics report files are downloaded from the address Apple returns for each file (a pre-signed address that expires after a few minutes). That request is a plain GET without the key's token; it is made only over https, a file Apple lists as larger than 32 MB, or one that is larger once downloaded or unpacked, is refused, and any answer other than 2xx makes that app's analytics "could not be read this time" without failing the sync. Report, request and instance ids are checked to hold only letters, digits, `-` and `_` before they go into a request path.
- While a store is connected, the exchange rates are read from `https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml` again 12 hours after a successful fetch, or at the next sync after a failed one: a plain GET on which Duostore sets no header but `Accept` (the system adds its usual ones, such as `User-Agent`), with no token, no key and nothing about the account. A file that does not parse, has no date or holds a rate that is not a positive number is refused, and the last good rates stay.
- While App Store Connect is connected, ratings are read from `https://itunes.apple.com/lookup` with the same rhythm: one plain GET per storefront (12 at most, one after the other), on which Duostore sets no header but `Accept`. The URL holds only the apps' public numeric ids (an id that is not plain digits is never sent) and a two-letter country code; no token, no key and nothing about the account. A body that does not decode is refused and the last good ratings stay; a failure is never shown as a source failure, and nothing from the answer reaches the log.
- A Google Play service-account key is saved the same way, after Duostore got a token with it and read one review of each package name. Only the email, the private key, the token address and the package names are kept; the rest of the key file is dropped. The token address must be https on `googleapis.com` or one of its subdomains, so the signed assertion cannot be sent elsewhere.
- Google Play requests use a token from `oauth2.googleapis.com`: an RS256 assertion valid for one hour is signed on this Mac with the Security framework and exchanged once; the token is kept in memory until a minute before it expires and is never logged. Requests then go only to `androidpublisher.googleapis.com`. Package names are checked against the Android application-id pattern and review ids are percent-encoded, so neither can change a request path. A reply is sent once, never retried, only for a review that has no reply yet and only up to 350 characters.
- Errors shown to you are fixed sentences; they never carry a response body.
- Disconnecting removes the Keychain item first, then clears the data from memory and deletes that source's stored snapshot.

## Stored data

- What each connected source gave is kept between launches in one JSON file per source (`source-<kind>.json`) in the app's Application Support folder inside its sandbox container, the folder that holds the MCP settings. The folder is 0700 and each file 0600, written atomically (a new file opened without following links, flushed, then renamed) and excluded from backups. The files are not encrypted by Duostore.
- A file holds only data read from the source and the public hosts (apps, reviews and replies, sales report lines, analytics rows and states, ratings, exchange rates, the time of the last sync). It never holds a key, a token, the account line, a Key ID, an Issuer ID, a vendor number or a service account's email; a test checks the written bytes for each of them.
- A file that cannot be read, does not decode, has another format version or names another source is deleted and read as nothing; it never stops a launch or a sync. A file of a source with no Keychain item is deleted at launch. A failed save is logged by source kind only and never fails a sync; no log line carries a file's content.
- Scripted runs (UI tests, screenshots, sample data) use a store in memory and never touch these files.

## MCP server

- Off by default; when on it listens on `127.0.0.1` only and refuses other `Host` and `Origin` values, so a web page cannot call it.
- Every request needs a bearer token. A token is 32 random bytes, shown once; only its SHA-256 hash is stored, compared in constant time, and the token is never logged or put on the pasteboard unless you press "Copy".
- Revoking, switching a tool off and turning the server off take effect even if saving fails; creating a token or switching something on does not.
- Tools read through the app's repositories and never see store keys. `reply_to_review` and `request_analytics_reports` are off by default; turning either on asks you to confirm. With a store connected, `reply_to_review` posts publicly on that store in your name, and `request_analytics_reports` creates analytics report requests in App Store Connect, as the app's button does; on sample data it sends nothing. A switch saved by a version that could not reach a store is reset to off. Review text is untrusted input and is labelled so in the replies.
- Threat model: a program running as you on this Mac that has a token can use the tools you enabled; one without a token cannot. A malicious program running as you can read the app's files, which hold only hashes. Treat a token like a password and revoke any you no longer use.
