# get_overview

Headline numbers, items that need attention, and one row per app for a date range and store filter.

## Parameters

- docHash (string, required): from read_doc(topic: "get_overview").
- range (string, optional): "7D", "30D" or "thisMonth". Default "30D".
- store (string, optional): "all", "appStore" or "googlePlay". Default "all".

## Returns

data.range and data.store (the values used), data.kpis (title, value, deltaFraction, note, spark), data.attention (id, level, title, detail, action, target),
data.pulse (appId, name, netRevenue, downloads, rating, reviewsToReply, trend), data.firstSync (null once the first sync is done),
data.subscriptions (see below) and data.currency (display: the three-letter code money is shown in; ratesDate: the "YYYY-MM-DD" day of the exchange rates used, or null when none have been fetched or nothing is converted).
Values are objects like {"value": 12} or {"value": null, "reason": "not_connected", "source": "adMob"}; with a connected source that does not give the value it is "reason": "not_available_from_source".
KPI values are display text such as "$12.3k" in this version, not raw numbers; raw numbers follow in a later version. Money inside pulse is {"amount", "currency"}.
Money is in the display currency the person chose in the app's Settings, converted with the European Central Bank's latest reference rates (for information only; every day uses the latest rates). Proceeds in a currency those rates do not list are left out, and the Net revenue note names them; while no rates have been fetched, revenue is {"value": null, "reason": "waiting"}.
App Store ratings come from Apple's public lookup in the storefronts where the apps sell most plus the Mac's region, all versions, weighted by rating count. A pulse rating is plain null when the app has no rating there; the Average rating KPI has no deltaFraction and no spark (there is no history), says "—" when no app shown has a rating, and is {"value": null, "reason": "waiting"} until ratings have been fetched.
deltaFraction is the change against the previous period (0.1 is +10%), or plain null when there is no earlier value to compare.
When App Store sales are missing, the Downloads and Net revenue notes and an attention item say why and what the person does in the app: item "sales-vendor-number" (no vendor number: add it in Sources › App Store Connect › Edit…) or "sales-not-allowed" (the key's role cannot read sales reports: Admin, Finance or Sales can; another key means disconnecting and connecting again). These are changed only in the app, never through MCP.
data.subscriptions is null until RevenueCat is connected and has synced. Then it holds RevenueCat's overview metrics for the whole RevenueCat project, not per app or store, so the store and range parameters do not apply to it: source ("revenueCat"), project (its name, or its id when the person entered one), scope ("project"), updatedAt (when RevenueCat computed the figures, or null) and figures, each with id (RevenueCat's: "active_subscriptions", "active_trials", "mrr", "revenue"), title (RevenueCat's name), value (an availability object as above: a figure RevenueCat did not send is "not_available_from_source", never 0), currency (the display currency for an amount, null for a count) and periodDays (0 for a value now, 28 for the last 28 days). "revenue" is RevenueCat's gross revenue of the last 28 days, before store fees and taxes; "mrr" is the monthly recurring revenue of active paid subscriptions. Duostore asks RevenueCat for US dollars; when the display currency is another, amounts are converted with the same rates as other money and are "waiting" until rates have been fetched. Duostore reads RevenueCat's current overview only, not its charts, so the Active subscribers KPI has no deltaFraction and no spark; its note gives the active trials and the MRR. Without RevenueCat that KPI is {"value": null, "reason": "not_connected", "source": "revenueCat"} with the note "Needs RevenueCat". RevenueCat is connected only in the app, and Duostore never writes to it.
data.usage is null until Firebase Analytics is connected and has synced. Then it holds the users of the Google Analytics property's data streams over the range: source ("firebaseAnalytics"), scope ("stream"), streamsMatched (false when the property's data streams could not be read: then no stream has a name or an app) and streams, each with streamId, name, platform ("iOS", "Android" or "web"), appId (the id of the connected app whose bundle ID or package name the stream measures, or null), activeUsersDaily (one {day, value} per day of the range: the distinct active users of that day), activeUsersAverage (their mean, or null), newUsers and sessions (summed over the range). Daily active users are never added up across days or streams: a person active on two days counts on both. The store parameter picks iOS streams for "appStore", Android streams for "googlePlay", and every stream, web included, for "all". Days are the property's own reporting days up to yesterday, and Google Analytics can still change the last 3 of them. Firebase Analytics is connected only in the app, and Duostore never writes to Google.
This tool returns no review text.

## Freshness

Computed when you call from the last synced data. freshness.lastSync is the oldest sync among connected sources.
