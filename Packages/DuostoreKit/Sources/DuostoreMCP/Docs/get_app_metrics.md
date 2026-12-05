# get_app_metrics

One app's funnel, release health, traffic sources and countries.

## Parameters

- docHash (string, required): from read_doc(topic: "get_app_metrics").
- appId (string, required): an id from list_apps. An unknown id is the error "Unknown app."
- range (string, optional): "7D", "30D" or "thisMonth". Default "30D".
- store (string, optional): "all", "appStore" or "googlePlay". Default "all".

## Returns

data.range and data.store (the values used), data.app (as in list_apps), data.funnel (title, value, ofPrevious), data.health (current and previous version,
rows with current and previous values), data.traffic (source, downloads, netRevenue, adSpend, roas, share),
data.countries (country, downloads, netRevenue, toPaid) and data.reviewsWaiting (reviews waiting for a reply).
Release health values (current and previous) are display text in this version, not raw numbers; raw numbers follow in a later version.
For an App Store app the "Average rating" row's current value is the rating of all versions from Apple's public lookup ("—" when it has none, {"value": null, "reason": "waiting"} until fetched); its previous value is not available.
Values the source did not give are {"value": null, "reason": "not_connected"} or, when the connected source cannot give them, "not_available_from_source"; release health versions are null then; ad spend is usually not_connected.
Money is in the display currency the person chose in the app's Settings, converted with the European Central Bank's latest reference rates. A country's netRevenue is plain null when part of it is in a currency those rates do not list. toPaid is a fraction (0.05 is 5%), or plain null when the source does not say which downloads became paid.
roas is {"value": null, "reason": "not_applicable"} for organic traffic, which has no ad spend. ofPrevious is plain null for the first step or when the step before is zero or missing.

## Freshness

Computed when you call from the last synced data. See freshness.lastSync.
