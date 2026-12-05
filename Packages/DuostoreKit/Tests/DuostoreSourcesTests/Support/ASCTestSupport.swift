import CryptoKit
@testable import DuostoreSources
import Foundation

enum ASCTestSupport {
    static func makeSigner() throws -> ASCTokenSigner {
        let credentials = try ASCCredentials(
            issuerID: "00000000-0000-0000-0000-000000000000",
            keyID: "DEMOKEY01",
            privateKeyPEM: P256.Signing.PrivateKey().pemRepresentation
        )
        return ASCTokenSigner(credentials: credentials)
    }

    static func makeClient(_ transport: ScriptedTransport, signer: ASCTokenSigner? = nil) throws -> ASCClient {
        try ASCClient(signer: signer ?? makeSigner(), transport: transport)
    }
}
