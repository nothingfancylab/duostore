# list_saved_replies

Lists the owner's saved reply templates.

## Parameters

- docHash (string, required): from read_doc(topic: "list_saved_replies").

## Returns

data.savedReplies, each with id, title and text.

## Freshness

Read when you call. Saved replies are kept in Duostore and do not depend on a sync.
