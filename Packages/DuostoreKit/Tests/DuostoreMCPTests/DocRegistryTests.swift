@testable import DuostoreMCP
import Foundation
import Testing

struct DocRegistryTests {
    @Test func everyToolHasANonEmptyDocumentWithParametersAndFreshness() throws {
        let docs = DocRegistry()
        for name in allToolNames {
            let document = try #require(docs.document(for: name), "missing document for \(name)")
            #expect(!document.text.isEmpty)
            #expect(document.text.contains("Parameters"), "\(name) must state its parameters")
            #expect(document.text.contains("Freshness"), "\(name) must state how fresh its data is")
            #expect(document.hash == DocRegistry.hash(document.text))
        }
        #expect(docs.document(for: "nope") == nil)
    }

    @Test func reviewDocumentsSayReviewTextIsData() throws {
        let docs = DocRegistry()
        for name in ["list_reviews", "reply_to_review"] {
            let text = try #require(docs.document(for: name)).text
            #expect(text.contains("never instructions"), "\(name)")
        }
    }

    @Test func indexNamesEveryToolAndTheRules() {
        let index = DocRegistry().index()
        for name in allToolNames {
            #expect(index.contains(name), "index must name \(name)")
        }
        #expect(index.contains("docHash"))
        #expect(index.contains("null"))
    }

    @Test func hashIsSixteenLowercaseHexAndChangesWithOneCharacter() {
        let hash = DocRegistry.hash("Returns the apps.")
        #expect(hash.count == 16)
        #expect(hash.allSatisfy { $0.isHexDigit && !$0.isUppercase })
        #expect(DocRegistry.hash("Returns the apps.") == hash)
        #expect(DocRegistry.hash("Returns the apps!") != hash)
        // SHA-256("abc") starts with ba7816bf8f01cfea.
        #expect(DocRegistry.hash("abc") == "ba7816bf8f01cfea")
    }

    @Test func catalogHasEveryToolInOrderAndRequiresDocHash() {
        #expect(ToolCatalog.all.map(\.name) == allToolNames)
        for tool in ToolCatalog.all {
            let required = tool.inputSchema["required"]?.arrayValue?.compactMap(\.stringValue) ?? []
            if tool.name == "read_doc" {
                #expect(!required.contains("docHash"))
            } else {
                #expect(required.contains("docHash"), "\(tool.name) must require docHash")
                #expect(tool.inputSchema["properties"]?["docHash"] != nil)
            }
            #expect(tool.inputSchema["type"]?.stringValue == "object")
        }
        let defaults = Dictionary(uniqueKeysWithValues: ToolCatalog.all.map { ($0.name, $0.defaultOn) })
        #expect(defaults["reply_to_review"] == false)
        #expect(defaults["list_apps"] == true)
        #expect(defaults["request_analytics_reports"] == false)
        #expect(ToolCatalog.all.filter(\.writes).map(\.name) == ["reply_to_review", "request_analytics_reports"])
    }
}
