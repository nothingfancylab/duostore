import DuostoreCore
import DuostoreDemo
@testable import DuostoreMCP
import Foundation
import Testing

struct SourceReportToolTests {
    @Test func sourceReportReturnsFiguresInOfferOrder() async throws {
        let outcome = await Harness().call("get_source_report", ["source": "adMob"])
        #expect(!outcome.isError, "\(outcome.text)")
        let data = try #require(json(outcome)["data"])
        let figures = try #require(data["figures"]?.arrayValue)
        #expect(figures.map { $0["id"]?.stringValue } == SourceOffer.of(.adMob).figures)
        #expect(figures.allSatisfy { $0["estimated"] == .bool(true) })
        #expect(data["daily"] == nil)
        #expect(data["breakdown"] == .null)
        #expect(data["source"]?.stringValue == "adMob")
        #expect(data["scope"]?.stringValue == "perApp")
        #expect(data["filters"] == ["range": "30D", "appId": .null, "store": .null])
        #expect(data["supportedFilters"] == ["range", "appId", "store"])
        #expect(data["rows"]?.arrayValue?.isEmpty == false)
        #expect(data["notes"]?.arrayValue != nil)
    }

    @Test func dailyTrueAddsSeries() async throws {
        let outcome = await Harness().call("get_source_report", ["source": "adMob", "daily": true])
        let earnings = try #require(json(outcome)["data"]?["daily"]?["earnings"]?.arrayValue)
        #expect(!earnings.isEmpty)
    }

    @Test func revenueCatStoreFilterIsRefused() async {
        let outcome = await Harness().call("get_source_report", ["source": "revenueCat", "store": "googlePlay"])
        #expect(outcome.isError)
        #expect(outcome.text == "RevenueCat does not support the `store` filter. Supported: range.")
    }

    @Test func revenueCatTakesARangeAndGivesItsDays() async throws {
        let outcome = await Harness().call(
            "get_source_report", ["source": "revenueCat", "range": "7D", "daily": true]
        )
        #expect(!outcome.isError, "\(outcome.text)")
        let data = try #require(json(outcome)["data"])
        #expect(data["filters"]?["range"] == "7D")
        for id in SourceOffer.of(.revenueCat).daily {
            #expect(data["daily"]?[id]?.arrayValue?.count == 7, "\(id)")
        }
    }

    @Test func revenueCatAcceptsStoreAllAsNoFilter() async throws {
        let outcome = await Harness().call("get_source_report", ["source": "revenueCat", "store": "all"])
        #expect(!outcome.isError, "\(outcome.text)")
        let data = try #require(json(outcome)["data"])
        #expect(data["filters"] == ["range": "30D", "appId": .null, "store": .null])
        #expect(data["supportedFilters"] == ["range"])
        #expect(data["scope"]?.stringValue == "project")
    }

    @Test func unknownSourceIsRefused() async {
        let outcome = await Harness().call("get_source_report", ["source": "stripe"])
        #expect(outcome.isError)
        #expect(outcome.text.contains("must be one of"))
    }

    @Test func unknownParameterIsRefused() async {
        let outcome = await Harness().call("get_source_report", ["source": "appStoreConnect", "app": "plumeroot"])
        #expect(outcome.isError)
        #expect(outcome.text
            == "Parameter `app` is not used by get_source_report. Use: appId, breakdown, daily, range, source, store.")
    }

    @Test func unknownBreakdownIsRefusedWithTheAllowedValues() async {
        let outcome = await Harness().call("get_source_report", ["source": "adMob", "breakdown": "planet"])
        #expect(outcome.isError)
        #expect(outcome.text == "Parameter `breakdown` must be one of: country, adUnit, format, event, version.")
    }

    @Test func aBreakdownTheSourceLacksIsRefused() async {
        let outcome = await Harness().call("get_source_report", ["source": "adMob", "breakdown": "version"])
        #expect(outcome.isError)
        #expect(outcome.text == "AdMob has no `version` breakdown. Supported: country, adUnit, format.")
    }

    @Test func adMobIsSplitByCountry() async throws {
        let outcome = await Harness().call("get_source_report", ["source": "adMob", "breakdown": "country"])
        #expect(!outcome.isError, "\(outcome.text)")
        let table = try #require(json(outcome)["data"]?["breakdown"])
        #expect(table["by"] == "country")
        let first = try #require(table["rows"]?.arrayValue?.first)
        #expect(first["label"] == "United States")
        let figures = try #require(table["figures"]?.arrayValue)
        #expect(figures.map { $0["id"]?.stringValue } == SourceOffer.of(.adMob).figures)
        #expect(figures.first { $0["id"] == "matchRate" }?["unit"] == "fraction")
        for id in SourceOffer.of(.adMob).figures {
            guard case .number? = first["values"]?[id] else {
                Issue.record("\(id) is not a plain number")
                continue
            }
        }
    }

    @Test func firebaseIsSplitByEvent() async throws {
        let outcome = await Harness().call("get_source_report", ["source": "firebaseAnalytics", "breakdown": "event"])
        #expect(!outcome.isError, "\(outcome.text)")
        let data = try #require(json(outcome)["data"])
        #expect(data["figures"]?.arrayValue?.map { $0["id"]?.stringValue } == SourceOffer.of(.firebaseAnalytics)
            .figures)
        #expect(data["breakdown"]?["by"] == "event")
        #expect(data["breakdown"]?["figures"]?.arrayValue?.map { $0["id"]?.stringValue } == ["eventCount", "users"])
    }

    /// The document's table says for each source what `SourceOffer` offers.
    @Test func theDocumentListsEveryOfferedFigure() throws {
        let text = try #require(DocRegistry().document(for: "get_source_report")).text
        for source in SourceKind.allCases {
            let offer = SourceOffer.of(source)
            let row = try #require(text.split(separator: "\n").first { $0.hasPrefix("| \(source.rawValue) |") })
            let cells = row.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            #expect(cells[3] == offer.figures.joined(separator: ", "), "\(source)")
            #expect(cells[5] == (offer.daily.isEmpty ? "none" : offer.daily.joined(separator: ", ")), "\(source)")
            let breakdowns = offer.breakdowns.map(\.rawValue).joined(separator: ", ")
            #expect(cells[6] == (breakdowns.isEmpty ? "none" : breakdowns), "\(source)")
        }
    }

    @Test func appStoreFilterNamesAppIdAsSupported() async {
        let outcome = await Harness().call("get_source_report", ["source": "appStoreConnect", "store": "appStore"])
        #expect(outcome.isError)
        #expect(outcome.text.hasSuffix("Supported: range, appId."))
    }

    @Test func listSourcesOffersNameAppId() async throws {
        let body = try await json(Harness().call("list_sources"))
        let sources = try #require(body["data"]?["sources"]?.arrayValue)
        let adMob = try #require(sources.first { $0["kind"]?.stringValue == "adMob" })
        #expect(adMob["offers"]?["filters"] == ["range", "appId", "store"])
        #expect(adMob["offers"]?["breakdowns"] == ["country", "adUnit", "format"])
    }

    @Test func missingSourceIsRefused() async {
        let outcome = await Harness().call("get_source_report", [:])
        #expect(outcome.isError)
        #expect(outcome.text.contains("`source` is required"))
    }

    @Test func invalidDailyIsRefused() async {
        let outcome = await Harness().call("get_source_report", ["source": "adMob", "daily": "yes"])
        #expect(outcome.isError)
        #expect(outcome.text == "Parameter `daily` must be true or false.")
    }

    @Test func unknownAppIsRefused() async {
        let outcome = await Harness().call("get_source_report", ["source": "adMob", "appId": "nope"])
        #expect(outcome.isError)
        #expect(outcome.text == "Unknown app.")
    }

    @Test func appFilterIsEchoed() async throws {
        let harness = Harness()
        let app = try #require(try await harness.repositories.apps.apps().first).id.rawValue
        let outcome = await harness.call(
            "get_source_report", ["source": "appStoreConnect", "appId": .string(app), "range": "7D"]
        )
        #expect(!outcome.isError, "\(outcome.text)")
        let data = try #require(json(outcome)["data"])
        #expect(data["filters"] == ["range": "7D", "appId": .string(app), "store": .null])
    }

    @Test func listSourcesCarriesOffers() async throws {
        let body = try await json(Harness().call("list_sources"))
        let sources = try #require(body["data"]?["sources"]?.arrayValue)
        #expect(!sources.isEmpty)
        for source in sources {
            #expect(source["offers"]?["filters"]?.arrayValue != nil, "\(source["kind"]?.stringValue ?? "")")
            #expect(source["offers"]?["scope"]?.stringValue != nil)
            #expect(source["offers"]?["figures"]?.arrayValue?.isEmpty == false)
            #expect(source["offers"]?["estimated"]?.arrayValue != nil)
            #expect(source["offers"]?["daily"]?.arrayValue != nil)
            let hasBreakdowns = ["googlePlay", "adMob", "firebaseAnalytics"].contains(source["kind"]?.stringValue)
            #expect(source["offers"]?["breakdowns"]?.arrayValue?.isEmpty == !hasBreakdowns)
        }
        let revenueCat = try #require(sources.first { $0["kind"]?.stringValue == "revenueCat" })
        #expect(revenueCat["offers"]?["filters"] == ["range"])
    }

    @Test func overviewKPIsCarryCovers() async throws {
        let data = try #require(try await json(Harness().call("get_overview"))["data"])
        let kpis = try #require(data["kpis"]?.arrayValue)
        #expect(!kpis.isEmpty)
        for kpi in kpis {
            #expect(kpi["covers"]?["stores"]?.arrayValue != nil)
            #expect(kpi["covers"]?["sources"]?.arrayValue != nil)
            for key in ["title", "value", "deltaFraction", "note", "spark"] {
                #expect(kpi[key] != nil, "kpi lost \(key)")
            }
        }
        for key in ["kpis", "pulse", "attention", "subscriptions", "usage", "ads", "googlePlaySales", "currency"] {
            #expect(data[key] != nil, "overview lost \(key)")
        }
    }

    @Test func emptyScenarioReportSaysNoData() async {
        let outcome = await Harness(.empty).call("get_source_report", ["source": "adMob"])
        #expect(outcome.isError)
        #expect(outcome.text.hasPrefix("No data from"))
    }

    @Test func sourceReportWithoutDocHashIsRefused() async {
        let outcome = await Harness().router.call(
            "get_source_report", arguments: ["source": "adMob"], client: nil
        )
        #expect(outcome.isError)
        #expect(outcome.text == "Read the doc first: read_doc(topic: \"get_source_report\")")
    }

    @Test func docsSayWhenToUse() throws {
        let docs = DocRegistry()
        for name in ["get_source_report", "get_overview", "get_app_metrics", "list_sources"] {
            let text = try #require(docs.document(for: name), "missing document for \(name)").text
            let lines = text.split(separator: "\n")
            #expect(lines.contains { $0.hasPrefix("When to use:") }, "\(name) must say when to use it")
        }
    }
}
