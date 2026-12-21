import DuostoreCore
@testable import DuostoreMCP
import Foundation
import Testing

/// A misspelt filter must never be ignored: the answer would cover every app without saying so.
struct UnknownParameterTests {
    @Test(arguments: allToolNames)
    func everyToolRefusesAParameterItDoesNotTake(_ tool: String) async {
        let harness = Harness()
        await harness.set(tool, on: true)
        let outcome = await harness.call(tool, ["app": "plumeroot"])
        #expect(outcome.isError)
        #expect(outcome.text.hasPrefix("Parameter `app` is not used by \(tool). "))
    }

    @Test func theErrorNamesTheParametersOfTheSchema() async {
        let outcome = await Harness().call("get_overview", ["app": "plumeroot"])
        #expect(outcome.text == "Parameter `app` is not used by get_overview. Use: range, store.")
        let topic = await Harness().call("read_doc", ["tool": "get_overview"])
        #expect(topic.text == "Parameter `tool` is not used by read_doc. Use: topic.")
    }

    @Test func theCallersTextStaysOutOfTheActivityLog() async {
        let harness = Harness()
        _ = await harness.call("list_reviews", ["secretText": "x"])
        #expect(await harness.activity.entries().first?.summary == "Error · Unknown parameter")
    }

    @Test func daysAreCalendarDaysNotTimes() async throws {
        let outcome = await Harness().call("get_overview")
        let kpis = try #require(json(outcome)["data"]?["kpis"]?.arrayValue)
        let day = try #require(kpis.first?["spark"]?.arrayValue?.first?["day"]?.stringValue)
        #expect(day.count == 10)
        #expect(!day.contains("T"))
    }
}
