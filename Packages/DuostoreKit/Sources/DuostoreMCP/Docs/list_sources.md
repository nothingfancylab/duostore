# list_sources

Lists every data source Duostore knows, so you can tell "no data" from "not connected".

## Parameters

- docHash (string, required): from read_doc(topic: "list_sources").

## Returns

data.sources, one entry per source: kind, name, group, state ("synced", "cached", "needsAction" or "notConnected"),
stateLabel, lastSync (time or null), detail (a short note or null), apps (ids of the apps it covers) and analytics.
analytics is null except for a synced App Store Connect source: then it is Apple's analytics reports over all its
apps, the state that needs the owner first, in the same shape as get_app_metrics' data.analytics without
impressions and coverage.
The detail of a synced Google Play source says that Google Play gives only reviews from the last week and that
Duostore keeps the ones it has read since the first sync.
The detail of a synced RevenueCat source says that RevenueCat gives its figures for the whole project, not per app
or store; its apps list is empty, and the figures themselves are in get_overview's data.subscriptions.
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
