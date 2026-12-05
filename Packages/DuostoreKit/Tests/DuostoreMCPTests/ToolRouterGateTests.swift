import DuostoreCore
import DuostoreDemo
@testable import DuostoreMCP
import Foundation
import Testing

struct ToolRouterGateTests {
    @Test func readDocWithoutTopicReturnsTheIndex() async throws {
        let outcome = await Harness().call("read_doc")
        #expect(!outcome.isError)
        let text = try #require(try json(outcome)["data"]?["text"]?.stringValue)
        for name in allToolNames {
            #expect(text.contains(name))
        }
    }

    @Test func readDocWithATopicReturnsTextAndItsHash() async throws {
        let harness = Harness()
        let outcome = await harness.call("read_doc", ["topic": "list_apps"])
        let data = try #require(try json(outcome)["data"])
        let text = try #require(data["text"]?.stringValue)
        let hash = try #require(data["docHash"]?.stringValue)
        #expect(!text.isEmpty)
        #expect(hash.count == 16)
        #expect(hash == DocRegistry.hash(text))
        #expect(hash == harness.hash(of: "list_apps"))
    }

    @Test func unknownTopicIsAnError() async {
        let outcome = await Harness().call("read_doc", ["topic": "nope"])
        #expect(outcome.isError)
        #expect(outcome.text == "Unknown topic. Call read_doc with no topic for the index.")
    }

    @Test func everyOtherToolRefusesABadDocHash() async {
        let harness = Harness()
        await harness.set("reply_to_review", on: true)
        await harness.set("request_analytics_reports", on: true)
        let tools = allToolNames.filter { $0 != "read_doc" }
        for tool in tools {
            let other = harness.hash(of: tools.first { $0 != tool } ?? "")
            let bad: [[String: JSONValue]] = [
                [:],
                ["docHash": ""],
                ["docHash": 7],
                ["docHash": .null],
                ["docHash": .string(other)]
            ]
            for arguments in bad {
                let outcome = await harness.router.call(tool, arguments: .object(arguments), client: nil)
                #expect(outcome.isError, "\(tool) \(arguments)")
                #expect(outcome.text == "Read the doc first: read_doc(topic: \"\(tool)\")", "\(tool)")
            }
        }
    }

    @Test func nonObjectArgumentsAreRefusedByTheGateOrNamed() async {
        let harness = Harness()
        let outcome = await harness.router.call("list_apps", arguments: .null, client: nil)
        #expect(outcome.text == "Read the doc first: read_doc(topic: \"list_apps\")")
        let weird = await harness.router.call("list_apps", arguments: .array([1]), client: nil)
        #expect(weird.isError)
    }

    @Test func unknownToolIsAnError() async {
        let outcome = await Harness().router.call("drop_tables", arguments: .object([:]), client: nil)
        #expect(outcome.isError)
        #expect(outcome.text == "Unknown tool.")
    }

    @Test func aToolSwitchedOffIsHiddenAndRefused() async {
        let harness = Harness()
        let writers: Set = ["reply_to_review", "request_analytics_reports"]
        #expect(await harness.router.visibleTools().map(\.name) == allToolNames.filter { !writers.contains($0) })
        await harness.set("list_apps", on: false)
        let visible = await harness.router.visibleTools().map(\.name)
        #expect(!visible.contains("list_apps"))
        #expect(visible.contains("read_doc"))
        let outcome = await harness.call("list_apps")
        #expect(outcome.isError)
        #expect(outcome.text == "This tool is turned off in Duostore.")
        await harness.set("read_doc", on: false)
        #expect(await harness.router.visibleTools().map(\.name).contains("read_doc"))
    }

    @Test func replyIsOffByDefault() async {
        let harness = Harness()
        let outcome = await harness.call("reply_to_review", ["reviewId": "x", "text": "hi"])
        #expect(outcome.isError)
        #expect(outcome.text == "This tool is turned off in Duostore.")
    }

    @Test func aReplyOnLiveDataGoesToTheRepository() async throws {
        let harness = Harness(isLive: true)
        await harness.set("reply_to_review", on: true)
        let waiting = try await harness.repositories.reviews.reviews(ReviewQuery(store: .all, view: .needsReply))
        let target = try #require(waiting.first)
        let outcome = await harness.call(
            "reply_to_review",
            ["reviewId": .string(target.id.rawValue), "text": "Thanks!"]
        )
        #expect(!outcome.isError)
        let after = try await harness.repositories.reviews.reviews(ReviewQuery(store: .all, view: .needsReply))
        #expect(after.count == waiting.count - 1)
    }

    @Test func replyInSampleModeRepliesAndTheReviewShowsAsReplied() async throws {
        let harness = Harness(isLive: false)
        await harness.set("reply_to_review", on: true)
        let waiting = try await harness.repositories.reviews.reviews(ReviewQuery(store: .all, view: .needsReply))
        let target = try #require(waiting.first)
        let outcome = await harness.call(
            "reply_to_review",
            ["reviewId": .string(target.id.rawValue), "text": "  Thanks for the note!  "]
        )
        #expect(!outcome.isError, "\(outcome.text)")
        let after = try await harness.repositories.reviews.reviews(ReviewQuery(store: .all, view: .all))
        let updated = try #require(after.first { $0.id == target.id })
        #expect(updated.state == .replied)
        #expect(updated.reply?.text == "Thanks for the note!")
        let entry = try #require(await harness.activity.entries().first)
        #expect(entry.wrote)
    }

    @Test func replyErrorsAreOneSentence() async throws {
        let harness = Harness()
        await harness.set("reply_to_review", on: true)
        let unknown = await harness.call("reply_to_review", ["reviewId": "no-such", "text": "hi"])
        #expect(unknown.text == "Unknown review.")
        let waiting = try await harness.repositories.reviews.reviews(ReviewQuery(store: .all, view: .needsReply))
        let target = try #require(waiting.first)
        let empty = await harness.call("reply_to_review", ["reviewId": .string(target.id.rawValue), "text": "   "])
        #expect(empty.isError)
        let missing = await harness.call("reply_to_review", ["reviewId": .string(target.id.rawValue)])
        #expect(missing.isError)
        #expect(missing.text.contains("text"))
    }

    @Test func malformedArgumentsNameTheParameter() async {
        let harness = Harness()
        let wrongType = await harness.call("list_reviews", ["limit": "many"])
        #expect(wrongType.isError)
        #expect(wrongType.text.contains("limit"))
        let fractional = await harness.call("list_reviews", ["offset": 1.5])
        #expect(fractional.text.contains("offset"))
        let range = await harness.call("get_overview", ["range": "year"])
        #expect(range.text.contains("range"))
        let store = await harness.call("get_overview", ["store": 3])
        #expect(store.text.contains("store"))
        let stars = await harness.call("list_reviews", ["stars": ["five"]])
        #expect(stars.text.contains("stars"))
        let state = await harness.call("list_reviews", ["replyState": "maybe"])
        #expect(state.text.contains("replyState"))
        let app = await harness.call("get_app_metrics", [:])
        #expect(app.text.contains("appId"))
        let appType = await harness.call("get_app_metrics", ["appId": 4])
        #expect(appType.text.contains("appId"))
    }

    @Test func repositoryFailuresNeverLeakTheirDescription() async {
        let harness = Harness(.sample)
        let failing = Repositories(
            apps: Failing(), metrics: harness.repositories.metrics, reviews: harness.repositories.reviews,
            sources: harness.repositories.sources, mcp: harness.repositories.mcp
        )
        let router = ToolRouter(
            repositories: failing, docs: harness.docs, settings: harness.settings, activity: harness.activity,
            isLive: { false }, now: { fixedNow }
        )
        let outcome = await router.call(
            "list_apps", arguments: .object(["docHash": .string(harness.hash(of: "list_apps"))]), client: nil
        )
        #expect(outcome.isError)
        #expect(outcome.text == "Duostore could not read that right now.")
    }
}

private struct Failing: AppsRepository {
    struct Secret: Error, CustomStringConvertible {
        var description: String {
            "secret-detail-xyz"
        }
    }

    func apps() async throws -> [AppSummary] {
        throw Secret()
    }

    func setPinned(_: [AppID]) async throws {
        throw Secret()
    }
}

struct ToolRouterRobustnessTests {
    @Test func readDocIgnoresSettings() async {
        let harness = Harness()
        let router = ToolRouter(
            repositories: harness.repositories, docs: harness.docs, settings: AllOff(), activity: harness.activity,
            isLive: { false }, now: { fixedNow }
        )
        #expect(await router.visibleTools().map(\.name) == ["read_doc"])
        let outcome = await router.call("read_doc", arguments: .object([:]), client: nil)
        #expect(!outcome.isError)
        let other = await router.call("list_apps", arguments: .object([:]), client: nil)
        #expect(other.text == "This tool is turned off in Duostore.")
    }

    @Test func aToolWithoutADocumentIsHiddenAndCannotBeCalled() async {
        let harness = Harness()
        let full = DocRegistry()
        var documents: [String: String] = [:]
        for name in allToolNames where name != "list_apps" {
            documents[name] = full.document(for: name)?.text
        }
        let docs = DocRegistry(documents: documents, index: full.index())
        let router = ToolRouter(
            repositories: harness.repositories, docs: docs, settings: harness.settings, activity: harness.activity,
            isLive: { false }, now: { fixedNow }
        )
        #expect(await !router.visibleTools().map(\.name).contains("list_apps"))
        let outcome = await router.call(
            "list_apps", arguments: .object(["docHash": .string(harness.hash(of: "list_apps"))]), client: nil
        )
        #expect(outcome.isError)
        #expect(outcome.text == "Duostore could not read that right now.")
        let topic = await router.call("read_doc", arguments: ["topic": "list_apps"], client: nil)
        #expect(topic.text == "Unknown topic. Call read_doc with no topic for the index.")
    }

    @Test func limitsAreClampedNotRejected() async throws {
        let harness = Harness(.stress)
        let huge = try #require(try await json(harness.call(
            "list_reviews",
            ["limit": 1e20, "replyState": "any"]
        ))["data"])
        #expect(huge["limit"]?.intValue == 200)
        let low = try #require(try await json(harness.call("list_reviews", ["limit": 0, "replyState": "any"]))["data"])
        #expect(low["limit"]?.intValue == 1)
        let offset = try #require(try await json(harness.call(
            "list_reviews",
            ["offset": -5, "replyState": "any"]
        ))["data"])
        #expect(offset["offset"]?.intValue == 0)
        let far = try #require(try await json(harness.call("list_reviews", ["offset": 1e20]))["data"])
        #expect(far["reviews"]?.arrayValue?.isEmpty == true)
    }

    @Test func schemaDoesNotPromiseWhatTheRouterClamps() throws {
        let list = try #require(ToolCatalog.all.first { $0.name == "list_reviews" })
        for key in ["limit", "offset"] {
            #expect(list.inputSchema["properties"]?[key]?["minimum"] == nil)
            #expect(list.inputSchema["properties"]?[key]?["maximum"] == nil)
        }
    }

    @Test func aBadDocHashNeverReachesARepository() async {
        let harness = Harness()
        let spy = Spy()
        let repositories = Repositories(
            apps: spy, metrics: spy, reviews: spy, sources: spy, mcp: harness.repositories.mcp
        )
        let router = ToolRouter(
            repositories: repositories, docs: harness.docs, settings: harness.settings, activity: harness.activity,
            isLive: { false }, now: { fixedNow }
        )
        await harness.set("reply_to_review", on: true)
        for tool in allToolNames where tool != "read_doc" {
            let hashes: [JSONValue] = [.null, "", "0000000000000000", 5]
            for hash in hashes {
                _ = await router.call(
                    tool,
                    arguments: ["docHash": hash, "appId": "x", "reviewId": "x", "text": "x"],
                    client: nil
                )
            }
        }
        #expect(spy.calls == 0)
        // Sanity: with the right hash the spy is reached.
        _ = await router.call("list_apps", arguments: ["docHash": .string(harness.hash(of: "list_apps"))], client: nil)
        #expect(spy.calls > 0)
    }
}

private struct AllOff: ToolSettings {
    func isOn(_: String) async -> Bool {
        false
    }

    func setOn(_: String, _: Bool) async throws {}
}

private final class Spy: AppsRepository, MetricsRepository, ReviewsRepository, SourcesRepository, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var calls: Int {
        lock.withLock { count }
    }

    private func touch() -> Touched {
        lock.withLock { count += 1 }
        return Touched()
    }

    struct Touched: Error {}

    func apps() async throws -> [AppSummary] {
        throw touch()
    }

    func setPinned(_: [AppID]) async throws {
        throw touch()
    }

    func overview(_: MetricQuery) async throws -> OverviewSnapshot {
        throw touch()
    }

    func product(_: AppID, _: MetricQuery) async throws -> ProductSnapshot {
        throw touch()
    }

    func currency() async throws -> CurrencyInfo {
        throw touch()
    }

    func reviews(_: ReviewQuery) async throws -> [Review] {
        throw touch()
    }

    func reviewFacets(_: ReviewQuery) async throws -> ReviewFacets {
        throw touch()
    }

    func needsReplyCount(_: StoreFilter) async throws -> Int {
        throw touch()
    }

    func sendReply(_: String, to _: ReviewID) async throws -> Review {
        throw touch()
    }

    func savedReplies() async throws -> [SavedReply] {
        throw touch()
    }

    func sources() async throws -> [SourceStatus] {
        throw touch()
    }

    func summary(now _: Date) async throws -> SyncSummary {
        throw touch()
    }

    func refresh() async throws {
        throw touch()
    }
}
