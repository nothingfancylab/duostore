@testable import DuostoreSources
import Foundation
import Testing

struct SourceErrorTests {
    @Test(arguments: [
        URLError.Code.notConnectedToInternet, .timedOut, .cannotFindHost, .networkConnectionLost
    ])
    func offlineCodesMapToOffline(code: URLError.Code) {
        #expect(SourceError(urlError: URLError(code)) == .offline)
    }

    @Test func otherCodesCarryOnlyTheRawValue() {
        let url = URL(string: "https://example.invalid/secret-path")
        let error = URLError(.secureConnectionFailed, userInfo: [NSURLErrorFailingURLErrorKey: url as Any])
        let mapped = SourceError(urlError: error)
        #expect(mapped == .transport(code: URLError.Code.secureConnectionFailed.rawValue))
        #expect(!String(describing: mapped).contains("secret-path"))
    }

    @Test func sentencesAreExact() {
        let notAnswering = "App Store Connect is not answering. Try again later."
        let expected: [(SourceError, String)] = [
            (.invalidKey,
             "This is not an App Store Connect private key. Choose the .p8 file you downloaded from App Store Connect."),
            (.unauthorized,
             "App Store Connect did not accept this key. Check the issuer ID and key ID, or create a new key."),
            (.forbidden,
             "This key is not allowed to read apps and reviews. Give it a role with that access in App Store Connect."),
            (.rateLimited(retryAfter: 120), "App Store Connect is limiting requests. Try again in 2 min."),
            (.rateLimited(retryAfter: 30), "App Store Connect is limiting requests. Try again in 1 min."),
            (.rateLimited(retryAfter: 0), "App Store Connect is limiting requests. Try again in 1 min."),
            (.rateLimited(retryAfter: 601), "App Store Connect is limiting requests. Try again in 11 min."),
            (.rateLimited(retryAfter: nil), "App Store Connect is limiting requests. Try again later."),
            (.offline, "Can't reach App Store Connect. Check this Mac's internet connection."),
            (.http(status: 500, code: "UNEXPECTED_ERROR"), notAnswering),
            (.badResponse, notAnswering),
            (.transport(code: -1200), notAnswering)
        ]
        for (error, sentence) in expected {
            #expect(error.sentence == sentence)
            #expect(SourceSentence.sentence(for: error) == sentence)
        }
    }

    @Test func anyOtherErrorReadsAsNotAnswering() {
        #expect(SourceSentence
            .sentence(for: CancellationError()) == "App Store Connect is not answering. Try again later.")
        #expect(SourceSentence.sentence(for: URLError(.badURL)) == SourceSentence.notAnswering(.appStoreConnect))
        #expect(SourceSentence.keychainRead == "Duostore could not read the key from the Keychain. Connect again.")
        #expect(SourceSentence.keychainSave == "Duostore could not save the key in the Keychain.")
    }
}
