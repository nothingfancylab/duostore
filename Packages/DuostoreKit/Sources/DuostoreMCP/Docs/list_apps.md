# list_apps

Lists the apps in the account.

## Parameters

- docHash (string, required): from read_doc(topic: "list_apps").

## Returns

data.apps, one entry per app: id (use it as appId elsewhere), name, stores (each store once: "appStore" or "googlePlay"),
listings (store, version, status), status (level and a sentence for the most severe listing) and isPinned.
An app can have two listings on one store, for example a live version and one waiting for review.
On live data a Google Play app has no listing: its version status is not read, so stores is ["googlePlay"], listings is empty
and the status sentence says the release status is not read. Its id is its package name; its name is the title on its
public Google Play page, or the package name until that has been read.
On live data a Google Play app whose package name is the bundle ID of an App Store Connect app (case ignored) is that
app: it appears once, with the App Store app's id, name and listings, and stores ["appStore", "googlePlay"]. Its Google
Play reviews carry that id as appId; their review ids still start with the package name.

## Freshness

Read when you call, from the last sync. See freshness.lastSync.
