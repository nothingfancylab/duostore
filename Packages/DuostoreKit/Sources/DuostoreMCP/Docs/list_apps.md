# list_apps

Lists the apps in the account.

## Parameters

- docHash (string, required): from read_doc(topic: "list_apps").

## Returns

data.apps, one entry per app: id (use it as appId elsewhere), name, stores (each store once: "appStore" or "googlePlay"),
listings (store, version, status), status (level and a sentence for the most severe listing) and isPinned.
An app can have two listings on one store, for example a live version and one waiting for review.

## Freshness

Read when you call, from the last sync. See freshness.lastSync.
