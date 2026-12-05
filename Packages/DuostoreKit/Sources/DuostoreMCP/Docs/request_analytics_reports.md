# request_analytics_reports

Turns on Apple's analytics reports, which give page views, impressions and traffic sources. This tool changes data
in the owner's App Store Connect account and is off until the owner turns it on in Duostore.

It does the same as the app's "Turn On Analytics Reports…" button: for each App Store app that has no ongoing
analytics report request (or only one Apple stopped), it creates one ongoing report request. Nothing else is
changed. Only call it when the owner asked for analytics reports to be turned on.

The key must have the Admin role. Apple delivers the first data 1–2 days after the request; until then
get_app_metrics shows the app's analytics state as "waiting".

## Parameters

- docHash (string, required): from read_doc(topic: "request_analytics_reports").

## Returns

data.created: how many report requests were created (0 when every app already has one), and data.note.

Each request is sent once and never retried. Calling again creates nothing for an app that has a request.
A key without the Admin role is the error "This key cannot turn on analytics reports. It needs the Admin role."
Without App Store Connect connected, or on sample data, the call is refused and nothing is sent.

## Freshness

The requests are made when you call. Duostore then syncs; the states in get_app_metrics and list_sources follow.
