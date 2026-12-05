# list_sources

Lists every data source Duostore knows, so you can tell "no data" from "not connected".

## Parameters

- docHash (string, required): from read_doc(topic: "list_sources").

## Returns

data.sources, one entry per source: kind, name, group, state ("synced", "cached", "needsAction" or "notConnected"),
stateLabel, lastSync (time or null), detail (a short note or null) and apps (ids of the apps it covers).
The detail of a synced Google Play source says that Google Play gives only reviews from the last week.

## Freshness

The state is read when you call. lastSync is when that source last finished a sync; null means never.
