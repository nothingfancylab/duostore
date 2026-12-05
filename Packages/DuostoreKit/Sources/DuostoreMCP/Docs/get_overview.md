# get_overview

Headline numbers, items that need attention, and one row per app for a date range and store filter.

## Parameters

- docHash (string, required): from read_doc(topic: "get_overview").
- range (string, optional): "7D", "30D" or "thisMonth". Default "30D".
- store (string, optional): "all", "appStore" or "googlePlay". Default "all".

## Returns

data.range and data.store (the values used), data.kpis (title, value, deltaFraction, note, spark), data.attention (id, level, title, detail, action, target),
data.pulse (appId, name, netRevenue, downloads, rating, reviewsToReply, trend), data.firstSync (null once the first sync is done)
and data.currency (display: the three-letter code money is shown in; ratesDate: the "YYYY-MM-DD" day of the exchange rates used, or null when none have been fetched or nothing is converted).
Values are objects like {"value": 12} or {"value": null, "reason": "not_connected", "source": "adMob"}; with a connected source that does not give the value it is "reason": "not_available_from_source".
KPI values are display text such as "$12.3k" in this version, not raw numbers; raw numbers follow in a later version. Money inside pulse is {"amount", "currency"}.
Money is in the display currency the person chose in the app's Settings, converted with the European Central Bank's latest reference rates (for information only; every day uses the latest rates). Proceeds in a currency those rates do not list are left out, and the Net revenue note names them; while no rates have been fetched, revenue is {"value": null, "reason": "waiting"}.
App Store ratings come from Apple's public lookup in the storefronts where the apps sell most plus the Mac's region, all versions, weighted by rating count. A pulse rating is plain null when the app has no rating there; the Average rating KPI has no deltaFraction and no spark (there is no history), says "—" when no app shown has a rating, and is {"value": null, "reason": "waiting"} until ratings have been fetched.
deltaFraction is the change against the previous period (0.1 is +10%), or plain null when there is no earlier value to compare.
When App Store sales are missing, the Downloads and Net revenue notes and an attention item say why and what the person does in the app: item "sales-vendor-number" (no vendor number: add it in Sources › App Store Connect › Edit…) or "sales-not-allowed" (the key's role cannot read sales reports: Admin, Finance or Sales can; another key means disconnecting and connecting again). These are changed only in the app, never through MCP.
This tool returns no review text.

## Freshness

Computed when you call from the last synced data. freshness.lastSync is the oldest sync among connected sources.
