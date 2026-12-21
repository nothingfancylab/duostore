# sync_now

When to use: before reading, when the data must be fresh; it fetches every connected source and changes nothing in any account.

Syncs every connected source now, the same as the app's sync, then lists the sources as list_sources does. It only reads from the sources: it changes nothing in any account. To read the fresh data, call the other tools afterwards.

Duostore already syncs every 15 minutes; check `lastSync` in list_sources first and call sync_now only when the data must be newer.

## Parameters

- docHash (string, required): from read_doc(topic: "sync_now").

It takes no other parameters. Any other parameter is refused, for example "Parameter `force` is not used by sync_now. It takes no parameters."

## Returns

- When the sync finishes: data.state "done" and data.sources, the same rows as list_sources' data.sources.
- When the sync finishes but a source could not be read: data.state "doneWithErrors", data.message (one sentence about what failed) and data.sources. The sources that failed keep their last good data, with state "cached" or "needsAction".
- When the sync has not finished after 45 seconds: data.state "running" and nothing else. The sync goes on in the app; call list_sources later to see when each source last synced, or call sync_now again to wait for it.

A call made while a sync is already running, started by the app or by another call, waits for that sync instead of starting a second one.

## Freshness

When the state is "done" or "doneWithErrors", the sources and freshness.lastSync are read after the sync. With "running", freshness.lastSync is usually from before the sync. In "sample" mode no source is read: the sample sources get the current time as their last sync.
