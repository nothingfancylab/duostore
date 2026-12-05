# get_app_metrics

One app's funnel, release health, traffic sources and countries.

## Parameters

- docHash (string, required): from read_doc(topic: "get_app_metrics").
- appId (string, required): an id from list_apps. An unknown id is the error "Unknown app."
- range (string, optional): "7D", "30D" or "thisMonth". Default "30D".
- store (string, optional): "all", "appStore" or "googlePlay". Default "all".

## Returns

data.range and data.store (the values used), data.app (as in list_apps), data.funnel (title, value, ofPrevious), data.health (current and previous version,
rows with current and previous values), data.traffic (source, downloads, pageViews, netRevenue, adSpend, roas, share),
data.countries (country, downloads, netRevenue, toPaid), data.reviewsWaiting (reviews waiting for a reply) and data.analytics.

## Analytics reports (App Store apps)

data.analytics is null for an app that is not on App Store Connect and for sample data. Otherwise it is
{state, sentence, requested, through, canRequest, impressions, coverage}:
- state: "notRequested" (analytics reports are off for this app), "waiting" (requested, no data yet; requested is
  the day it was requested from this Mac, or null when Apple does not say), "loaded" (through is the last day with
  data), "stopped" (Apple stopped the request after a long time unread), "notAllowed" (the key's role cannot read
  them) or "unreadable" (could not be read this time; what was read before is still used).
- sentence: what the app shows about that state. canRequest is true when request_analytics_reports would create a request.
- impressions: times the app was shown on the App Store in the counted days, or null.
- coverage: null, or a sentence when only part of the range is covered (Apple keeps report files 35 days and has
  data only from the request on). Then page views, impressions and traffic count only the covered days.

With analytics loaded, the "Store page views" funnel step is the sum of page views, and the "Downloads" step's
ofPrevious is first-time downloads divided by page views over the same covered days (at most 1).
Traffic rows then come from the analytics reports: one per source type (such as "App Store search" or
"Web referrer") with pageViews and share (of page views); their downloads is null, and netRevenue, adSpend and
roas are not_available_from_source. Apple leaves out rows from fewer than 5 users and adds a little noise, so small
numbers are approximate.
Release health values (current and previous) are display text in this version, not raw numbers; raw numbers follow in a later version.
For an App Store app the "Average rating" row's current value is the rating of all versions from Apple's public lookup ("—" when it has none, {"value": null, "reason": "waiting"} until fetched); its previous value is not available.
Values the source did not give are {"value": null, "reason": "not_connected"} or, when the connected source cannot give them, "not_available_from_source"; release health versions are null then; ad spend is usually not_connected.
Money is in the display currency the person chose in the app's Settings, converted with the European Central Bank's latest reference rates. A country's netRevenue is plain null when part of it is in a currency those rates do not list. toPaid is a fraction (0.05 is 5%), or plain null when the source does not say which downloads became paid.
roas is {"value": null, "reason": "not_applicable"} for organic traffic, which has no ad spend. ofPrevious is plain null for the first step or when the step before is zero or missing.

## Freshness

Computed when you call from the last synced data. See freshness.lastSync.
