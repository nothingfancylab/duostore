# get_app_metrics

When to use: one app across the sources that have data for it. For one source's own figures over all its apps use get_source_report.

One app's funnel, release health, traffic sources and countries.

## Parameters

- docHash (string, required): from read_doc(topic: "get_app_metrics").
- appId (string, required): an id from list_apps. An unknown id is the error "Unknown app."
- range (string, optional): "7D", "30D" or "thisMonth". Default "30D".
- store (string, optional): "all", "appStore" or "googlePlay". Default "all". The funnel, traffic, countries, analytics and release health of an App Store app, also of one on both stores, are its App Store figures, so with "googlePlay" they are not_available_from_source, empty or null; Google Play's own installs, rating and crashes are in get_source_report (source "googlePlay", with this appId).

## Returns

data.range and data.store (the values used), data.app (as in list_apps), data.funnel (title, value, ofPrevious), data.health (current and previous version,
rows with current and previous values), data.traffic (source, downloads, pageViews, netRevenue, share),
data.countries (country, downloads, netRevenue, toPaid), data.reviewsWaiting (reviews waiting for a reply), data.analytics, data.usage, data.usageStreams and data.ads.

## Users (Firebase Analytics)

data.usage is null unless Firebase Analytics is connected and one of the property's data streams measures this app (an App Store app by its bundle ID, a Google Play app by its package name). Otherwise it is one stream as in get_overview's data.usage.streams: daily active users over the range (never added up across days), their average, and new users and sessions summed over the range. For an app on both stores it is the iOS stream with "all", else the stream of the store asked for.
data.usageStreams is every stream that measures this app and that the store parameter shows, each in that same shape, iOS first: an app on both stores has its iOS and its Android stream with "all", one of them with "appStore" or "googlePlay". It is empty when there is none. Active users are never added up across streams: the same person can use both.
The release health "Adoption" row is the share of the last 7 days' active users of that stream on the current and on the previous version, as display text such as "75%"; someone who updated in those days counts on both versions. It is {"value": null, "reason": "not_connected", "source": "firebaseAnalytics"} without Firebase Analytics, and not_available_from_source when no stream matches the app, the stream had no users, or the version is not known (Google Play apps have no version in this version).

## Ad earnings (AdMob)

data.ads is null unless AdMob is connected and one of the AdMob account's apps is linked to this app (an App Store app by its App Store ID, a Google Play app by its package name). Otherwise it is {earnings, impressions, estimated} over the range, as in get_overview's data.ads apps: earnings in the display currency, estimated always true. With "all" it adds the iOS and the Android app; "appStore" and "googlePlay" count that store's app only, and it is null when none is linked there. It is never part of net revenue.

## Analytics reports (App Store apps)

data.analytics is null for an app that is not on App Store Connect, with store "googlePlay" and for sample data. Otherwise it is
{state, sentence, requested, through, canRequest, impressions, pageTypes, coverage}, about this app alone (list_sources
combines all apps into one state):
- state: "notRequested" (analytics reports are off for this app), "waiting" (requested, no data yet; requested is
  the day it was requested from this Mac, or null when Apple does not say), "loaded" (through is the last day with
  data), "stopped" (Apple stopped the request after a long time unread), "notAllowed" (the key's role cannot read
  them) or "unreadable" (could not be read this time; what was read before is still used).
- sentence: what the app shows about that state. canRequest is true when request_analytics_reports would create a request.
- impressions: times the app was shown on the App Store in the counted days, or null.
- pageTypes: the page views of the counted days split by the kind of App Store page viewed, or null when there are
  no page view figures for the range. Each is {pageType, pageViews, sources}: pageType is Apple's "Page Type" (such
  as "Product page", "Store sheet" or "No page"), and sources is [{source, pageViews}] for that page type alone. Both
  lists are most first. The "Product page views" funnel step counts only "Product page" and "Store sheet" (the
  product page another app opens), as Apple's own metric does; "Media view" and "Developer page" are not in it.
  "Not given" means Apple gave no page type, or the day was read by an earlier version of Duostore and Duostore has
  not been able to read its file again; while there are such views they are not counted and the "Downloads" step
  has no ofPrevious. When none of the typed views is of the product page either, the step has no value.
- coverage: null, or a sentence when only part of the range is covered (Apple keeps report files 35 days and has
  data only from the request on). Then page views, impressions and traffic count only the covered days.

With analytics loaded, the "Product page views" funnel step is the sum of product page views, and the "Downloads" step's
ofPrevious is first-time downloads divided by product page views over the same covered days (at most 1). People can
also download from the search results without opening the page, so it is an indication, not an exact conversion rate.
Traffic rows then come from the analytics reports: one per source type (such as "App Store search" or
"Web referrer") with pageViews and share, both of product page views; their downloads is null, and netRevenue is
not_available_from_source. Apple leaves out rows from fewer than 5 users and adds a little noise, so small
numbers are approximate.
Release health values (current and previous) are display text in this version, not raw numbers; raw numbers follow in a later version.
For an App Store app the "Average rating" row's current value is the rating of all versions from Apple's public lookup ("—" when it has none, {"value": null, "reason": "waiting"} until fetched); its previous value is not available.
Values the source did not give are {"value": null, "reason": "not_connected"} or, when the connected source cannot give them, "not_available_from_source"; release health versions are null then.
Money is in the display currency the person chose in the app's Settings, converted with the European Central Bank's latest reference rates. A country's netRevenue is plain null when part of it is in a currency those rates do not list. toPaid is a fraction (0.05 is 5%), or plain null when the source does not say which downloads became paid.
ofPrevious is plain null for the first step or when the step before is zero or missing.

## Freshness

Computed when you call from the last synced data. See freshness.lastSync.
