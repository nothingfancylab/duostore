import DuostoreCore
import Foundation

public extension SourceError {
    /// The one sentence the person reads for this failure. It never carries a response detail.
    var sentence: String {
        switch self {
        case .invalidKey:
            "This is not an App Store Connect private key. Choose the .p8 file you downloaded from App Store Connect."
        case .unauthorized:
            "App Store Connect did not accept this key. Check the issuer ID and key ID, or create a new key."
        case .forbidden:
            "This key is not allowed to read apps and reviews. Give it a role with that access in App Store Connect."
        case let .rateLimited(retryAfter):
            if let retryAfter {
                "App Store Connect is limiting requests. Try again in \(Self.minutes(retryAfter)) min."
            } else {
                "App Store Connect is limiting requests. Try again later."
            }
        case .offline:
            "Can't reach App Store Connect. Check this Mac's internet connection."
        case .http, .badResponse, .transport:
            SourceSentence.notAnswering
        }
    }

    /// Seconds rounded up to whole minutes, at least 1.
    private static func minutes(_ seconds: TimeInterval) -> Int {
        max(1, Int((seconds / 60).rounded(.up)))
    }
}

/// Sentences for failures around a source that are not a `SourceError` case.
public enum SourceSentence {
    public static let notAnswering = "App Store Connect is not answering. Try again later."
    public static let keychainRead = "Duostore could not read the key from the Keychain. Connect again."
    public static let keychainSave = "Duostore could not save the key in the Keychain."

    /// A `SourceError`'s sentence, or a `SourceFailure`'s own fixed sentence; any other error reads as
    /// "not answering", never as its description.
    public static func sentence(for error: any Error) -> String {
        if let failure = error as? SourceFailure {
            return failure.message
        }
        return (error as? SourceError)?.sentence ?? notAnswering
    }
}
