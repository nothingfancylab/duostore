# get_source_report

When to use: one source's own figures (App Store Connect, Google Play, RevenueCat, AdMob or Firebase Analytics), never combined with another source.

One connected source's figures for a range, as that source reports them: totals, one row per app or data stream, and on request a daily series per figure.
For the combined headline numbers use get_overview; for one app across its sources use get_app_metrics. list_sources gives each source's offers (the same table as below) and its state.

## Parameters

- docHash (string, required): from read_doc(topic: "get_source_report").
- source (string, required): "appStoreConnect", "googlePlay", "revenueCat", "adMob" or "firebaseAnalytics". Anything else is refused with "Parameter `source` must be one of: …".
- range (string, optional): "7D", "30D" or "thisMonth". Default "30D". Only for sources with the `range` filter.
- appId (string, optional): only this app, an id from list_apps. An unknown id is the error "Unknown app." Only for sources with the `appId` filter.
- store (string, optional): "all", "appStore" or "googlePlay". "all" is the same as leaving it out and is accepted for every source. "appStore" or "googlePlay" only for sources with the `store` filter.
- breakdown (string, optional): "country", "adUnit", "format", "event" or "version". Also splits the figures by this, in data.breakdown. AdMob offers "country", "adUnit" and "format", Firebase Analytics "event"; the other sources have none. Anything else is refused with "Parameter `breakdown` must be one of: …".
- daily (boolean, optional): true adds a daily series for each figure that has one. Default false.

A filter the source does not support is refused, never ignored, with an error that names the filters it does support, for example "RevenueCat does not support the `store` filter. Supported: none." Filters are named after their parameters (`range`, `appId`, `store`) in errors, in data.supportedFilters and in list_sources' offers.
Any other parameter is refused too, for example "Parameter `app` is not used by get_source_report. Use: appId, breakdown, daily, range, source, store."
A breakdown the source does not offer is refused too, for example "RevenueCat has no `country` breakdown. Supported: none."

## Sources

| source | filters | scope | figures (in this order) | estimated | daily series | breakdowns |
|---|---|---|---|---|---|---|
| appStoreConnect | range, appId | perApp | netRevenue, downloads, rating | none | netRevenue, downloads | none |
| googlePlay | range, appId | perApp | earnings, estimatedSales | estimatedSales | earnings, estimatedSales | none |
| revenueCat | none | project | active_subscriptions, active_trials, mrr, revenue | none | none | none |
| adMob | range, appId, store | perApp | earnings, impressions, clicks, adRequests, matchRate, clickRate, rpm | all | earnings, impressions, clicks, adRequests | country, adUnit, format |
| firebaseAnalytics | range, appId, store | perStream | activeUsers, newUsers, sessions, users, users7Day, users28Day, crashFreeUsers, crashAffectedUsers, retentionDay1, retentionDay7, revenue, purchaseRevenue, adRevenue | none | activeUsers, newUsers, sessions, revenue, purchaseRevenue, adRevenue | event |

- appStoreConnect: App Store sales and downloads, the same numbers as get_overview's Net revenue and Downloads for the App Store. rating is the count-weighted mean of the apps' ratings (all versions) from Apple's public lookup, with no daily series; it is {"value": null, "reason": "waiting"} until ratings have been fetched, and not_available_from_source with the note "No ratings yet." when none of the apps has a rating. netRevenue has no original amount, because App Store proceeds come in many currencies.
- googlePlay: earnings are what Google pays after its service fee, the taxes it withholds and refunds, from Google's monthly earnings reports, which cover the days up to the last report. estimatedSales are item prices before tax and Google's fee for the days after it: an estimate, never earnings. The two are never added together. earnings is {"value": null, "reason": "waiting"} when no day of the range is in an earnings report yet. Without a reports address entered in the app, or when the report files cannot be read, both are not_available_from_source and a note says why.
- revenueCat: RevenueCat's current overview for the whole RevenueCat project, not per app, store or range, so it takes no filter and has no rows and no daily series. revenue is the gross revenue of the last 28 days before store fees and taxes, and a note says over how many days; mrr is the monthly recurring revenue of active paid subscriptions.
- adMob: estimated earnings, impressions, clicks and ad requests. matchRate is the share of ad requests that got an ad, clickRate the share of impressions that were clicked (both fractions), and rpm the estimated earnings per 1,000 impressions (money). Each is worked out from the summed counts, so never add or average them; one that would divide by zero is not_available_from_source. Every AdMob value is an estimate that AdMob can still change for a few days; Duostore reads the last 3 days again at every sync. store picks iOS apps for "appStore" and Android apps for "googlePlay". Ad earnings are never part of net revenue.
  clicks, adRequests, matchRate, clickRate and the breakdowns come from a second read. When AdMob refuses it or it cannot be read, those four are not_available_from_source, their daily series and the breakdown's rows are empty, data.breakdown.totalRows is not_available_from_source too, and a note says why; after an update of Duostore those four and totalRows are {"value": null, "reason": "waiting"} until the next sync. earnings, impressions and rpm do not need it.
  breakdown "country": key is the two-letter country code, label the country's English name. "adUnit": key is the ad unit id, label its name in AdMob, or the id when the name could not be read. "format": key and label are AdMob's ad format, such as "banner". A row AdMob gave no country, ad unit or format for has label "Unknown". The rows follow the same filters as the totals and are sorted by earnings, then impressions; each is worked out from its own rows.
- firebaseAnalytics: one row per data stream. activeUsers is a daily average over the range (the mean of each day's distinct active users), rounded to one decimal as in get_overview, never a sum of days; the total adds the streams' averages, unlike get_overview's data.usage, which never adds streams together, so a person using two streams counts twice here. newUsers and sessions are summed over the range. store picks iOS streams for "appStore" and Android streams for "googlePlay".
  users are the distinct users over the whole range; users7Day and users28Day those of the last 7 and 28 days, whatever the range. crashFreeUsers is the share of users without a crash (a fraction) and crashAffectedUsers how many had one, both over the range. They count only the crashes that Firebase Crashlytics reports to Google Analytics, so an app without Crashlytics reads as 100% crash-free; web streams have neither, and nor has a property with only web streams.
  retentionDay1 and retentionDay7 are fractions: of the users whose first session was 35 to 8 days before the day of the last sync, the share active 1 and 7 days later. Those first days are the same for every range, and end 8 days before so that day 7 is over for the newest of them; right after midnight UTC it can still be running for a property in a time zone west of UTC, and the next sync corrects it. A day nobody came back on is 0; a day Google Analytics withheld is not_available_from_source.
  Distinct users, crash figures and retention cannot be added up or averaged. Without a filter the totals are Google's own figures for the whole property, which can be less than the rows together, since a person can use two streams. A filter that keeps one stream gives that stream's. One that keeps several gives not_available_from_source with a note: read data.rows. When Google Analytics gives no figures for a stream, range or retention day (it leaves out very small groups), they are not_available_from_source, never 0. When it gives retention only for the whole property, the rows have none and a note says so.
  revenue is what the app logged to Firebase (purchases and ads together), purchaseRevenue and adRevenue its two parts. It overlaps the stores' and AdMob's own figures, so never add them.
  breakdown "event": key and label are the event's name. Its figures are not those of the table: eventCount, how often it was logged over the range, added up over the kept streams, and users, its distinct users, which is not_available_from_source for an event found in several streams; filter to one stream (appId and store) to get it. The rows are sorted by eventCount.
  Users and crash figures, revenue, events and retention are four separate reads. When Google Analytics refuses one or it cannot be read, its figures (or the breakdown's totalRows) are not_available_from_source and a note says why; the others stay. After an update of Duostore they are {"value": null, "reason": "waiting"} until the next sync, and so are users, crash figures and events when the last sync was before the range's last day.

## Returns

- data.source, data.scope ("perApp", "perStream" or "project") and data.asOf, or null: for appStoreConnect, googlePlay, adMob and firebaseAnalytics the last day the source's data covers, as "YYYY-MM-DD" (the newest day with data, or the newest day that is final without any; for googlePlay the newest day the report files give); for revenueCat the time RevenueCat computed its figures, as an ISO 8601 time.
- data.filters: {range, appId, store}, the values used. range is null for a source without the `range` filter; appId and store are null when not given (store "all" is null).
- data.supportedFilters: the source's filters, as in the table.
- data.figures: the totals, each {id, title, unit ("count", "money", "rating" or "fraction", a share of one: 0.98 means 98%), value, currency, original, estimated}.
  value is {"value": 12.5} or {"value": null, "reason": …} as in every tool ("waiting" until exchange rates have been fetched, for Firebase Analytics' activeUsers, distinct users, crash figures and events on the 1st, when thisMonth has no day yet, or for figures a new version of Duostore reads until its first sync, "not_available_from_source" when the source did not give it). Money is a plain number in the display currency the person chose in the app's Settings, converted with the European Central Bank's latest reference rates; currency is that code (null for a count, rating or fraction). original is {"amount", "currency"} in the source's own currency, or null when the source mixes currencies or the figure is not money. estimated is true for the estimates in the table.
  An appId or store filter that keeps no row gives figures, and a breakdown's totalRows, that are not_available_from_source, never 0.
- data.daily (only with daily: true): {"<figure id>": [{"day", "value"}, …]} for the figures with a daily series, day as "YYYY-MM-DD"; {} for RevenueCat. For AdMob and Firebase Analytics each series ends on data.asOf: the days of the range after it have not been read and are left out, never 0, while a day up to it without any data is 0.
- data.rows: one per app (perApp) or data stream (perStream), each {appId (the list_apps id it matches, or null), sourceId (the source's own id), name, store ("appStore", "googlePlay" or null), figures (as above)}. Empty for RevenueCat.
- data.breakdown: null unless `breakdown` was given, else {by, figures, rows, totalRows, truncated}. by is the breakdown.
  figures describes the columns once: [{id, title, unit, currency, estimated}], as in data.figures; [] when there are no rows.
  rows is [{key, label, values}], largest first, at most 50. values is {"<figure id>": value}, each a plain number such as 12.5, or {"value": null, "reason": …} when there is none. Amounts in the source's own currency (original) are not given per breakdown row, only in data.figures and data.rows.
  totalRows is how many rows there were, a plain number: 0 means the source was read and had nothing there. When the breakdown was not read it is {"value": null, "reason": …} and rows is []. truncated is true when rows were left out.
- data.notes: sentences about the numbers, such as a currency the rates do not list or RevenueCat covering the whole project.

Errors: "No data from <source> yet. Connect it in Duostore's Sources screen, or wait for its first sync." when the source is not connected or has not synced. Sources are connected only in the app, never through MCP. This tool returns no review text.

## Freshness

Computed when you call from the last synced data. data.asOf says how far this source's data goes; freshness.lastSync is the oldest sync among connected sources.
