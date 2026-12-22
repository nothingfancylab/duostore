# list_sources

When to use: what is connected, when it last synced, and what each source offers to get_source_report.

Lists every data source Duostore knows, so you can tell "no data" from "not connected".

## Parameters

- docHash (string, required): from read_doc(topic: "list_sources").

## Returns

data.sources, one entry per source: kind, name, group, state ("synced", "cached", "needsAction" or "notConnected"),
stateLabel, lastSync (time or null), detail (a short note or null), apps (ids of the apps it covers, as list_apps gives them: a Google Play app that is also an App Store app has the
App Store app's id), analytics and offers.
offers is what get_source_report gives for that source, whether or not it is connected: {filters ("range", "appId", "store", named as get_source_report's parameters), scope ("perApp", "perStream" or "project"), figures (figure ids in order), estimated (the figure ids that are estimates), daily (the figure ids with a daily series), breakdowns (the values get_source_report's `breakdown` accepts for this source: "country" and "version" for Google Play, "country", "adUnit" and "format" for AdMob, "event" for Firebase Analytics, none for the others)}. RevenueCat's only filter is range, because its figures are for the whole project.
analytics is null except for a synced App Store Connect source: then it is Apple's analytics reports over all its
apps as one state, in the same shape as get_app_metrics' data.analytics without impressions, pageTypes and coverage. A
state that needs the owner comes first ("notAllowed", "notRequested", "stopped", "unreadable"). Otherwise it is
"loaded" as soon as one app has data, with through the oldest last day of the loaded apps, and "waiting" only
when no app has data yet. get_app_metrics has each app's own state.
The detail of a synced Google Play source says that Google Play gives only reviews from the last week and that
Duostore keeps the ones it has read since the first sync; with a reports address it also says how far Google's
monthly earnings reports go, or why the report files cannot be read, and what to change when Google refuses the
installs, ratings or crash files. With or without a reports address it says what to enable when Google refuses the
crash and ANR rates, or that they could not be read this time. Those figures are in get_source_report (source "googlePlay").
The detail of a synced RevenueCat source says that RevenueCat gives its figures for the whole project, not per app
or store; when RevenueCat refuses the daily charts it also says which permission the key needs, or that some of them
could not be read this time. Its apps list is empty. The current figures are in get_overview's data.subscriptions, and
with their daily series and the revenue in a range in get_source_report (source "revenueCat").
The detail of a synced Firebase Analytics source says that Google Analytics can still change the last 3 days and
that Duostore reads them again at every sync; when the property's data streams could not be read it also says that
the numbers stay for the whole property and how to fix it. Its apps list is empty; the figures are in
get_overview's data.usage and get_app_metrics' data.usage, and with distinct users, crash-free users, retention,
revenue and events in get_source_report (source "firebaseAnalytics").
The detail of a synced AdMob source says that its earnings are estimates that can change for a few days, that
Duostore reads the last 3 days again at every sync, and that they show beside net revenue, never added to it. Its
apps list is empty; the figures are in get_overview's data.ads and get_app_metrics' data.ads, and with
clicks, ad requests and the split by country, ad unit and format in get_source_report (source "adMob"). When Google no longer
accepts the sign-in (revoked, or 7 days passed with the consent screen in Testing), it is "needsAction" with the
detail "Google signed Duostore out of AdMob. Connect it again." AdMob is connected only in the app, with a Google
sign-in in the browser; no tool signs in or touches its credentials.
The detail of a synced App Store Connect source also says what is missing and what the person does in the app:
without a vendor number, "Add your vendor number in Sources › App Store Connect › Edit…"; with a key whose role
cannot read sales reports, which roles can and that another key means disconnecting and connecting again.
Connections are changed only in the app (Sources › Edit…, Disconnect…), never through MCP. The one exception is
request_analytics_reports, off unless the owner turns it on, which does what the app's "Turn On Analytics Reports…"
button does.

## Freshness

The state is read when you call. lastSync is when that source last finished a sync; null means never. Right after
the app starts, a source shows the data stored at its last sync with state "cached" and that sync's lastSync until
the new sync finishes. A failed sync keeps the last good data, with state "cached" (or "needsAction" when the owner
must fix the connection in the app).
