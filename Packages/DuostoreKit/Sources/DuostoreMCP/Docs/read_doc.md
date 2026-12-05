# read_doc

Returns the index of all tools, or the document of one tool together with its docHash.

## Parameters

- topic (string, optional): a tool name, or "index". Leave it out for the index.

## Returns

data.topic, data.text (Markdown) and data.docHash (16 hex characters; null for the index).
An unknown topic is an error.

## Freshness

The documents ship with the app and change only when the app updates. A changed document has a new docHash.
