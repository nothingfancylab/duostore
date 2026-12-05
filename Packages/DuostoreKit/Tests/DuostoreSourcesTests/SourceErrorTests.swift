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
}
