import DuostoreCore
import Foundation

public extension SourceError {
    /// The sentence for an App Store Connect failure.
    var sentence: String {
        sentence(for: .appStoreConnect)
    }

    /// The one sentence the person reads for this failure of `kind`. It never carries a response detail.
    func sentence(for kind: SourceKind) -> String {
        let name = kind.displayName
        switch self {
        case .invalidKey, .unauthorized, .forbidden:
            switch kind {
            case .googlePlay: return googlePlayKeySentence
            case .revenueCat: return revenueCatKeySentence
            case .firebaseAnalytics: return firebaseKeySentence
            case .adMob: return adMobKeySentence
            default: return appStoreKeySentence
            }
        case let .rateLimited(retryAfter):
            if let retryAfter {
                return "\(name) is limiting requests. Try again in \(Self.minutes(retryAfter)) min."
            }
            return "\(name) is limiting requests. Try again later."
        case .offline:
            return "Can't reach \(name). Check this Mac's internet connection."
        case .http, .badResponse, .transport:
            return SourceSentence.notAnswering(kind)
        }
    }

    private var appStoreKeySentence: String {
        switch self {
        case .unauthorized:
            "App Store Connect did not accept this key. Check the issuer ID and key ID, or create a new key."
        case .forbidden:
            "This key is not allowed to read apps and reviews. Give it a role with that access in App Store Connect."
        default:
            "This is not an App Store Connect private key. Choose the .p8 file you downloaded from App Store Connect."
        }
    }

    private var googlePlayKeySentence: String {
        switch self {
        case .unauthorized:
            "Google did not accept this service account key. Check that the key still exists in Google Cloud, "
                + "or create a new one."
        case .forbidden:
            "This service account cannot read these apps' reviews. Enable the Google Play Android Developer API, "
                + "and invite the account in Play Console › Users and permissions."
        default:
            "This is not a Google service account key. Choose the JSON key file you downloaded from Google Cloud."
        }
    }

    private var firebaseKeySentence: String {
        switch self {
        case .unauthorized:
            "Google did not accept this service account key. Check that the key still exists in Google Cloud, "
                + "or create a new one."
        case .forbidden:
            "This service account cannot read this Google Analytics property. Enable the Google Analytics Data "
                + "API, and add the account’s email as a Viewer in Admin › Access Management under Property."
        default:
            "This is not a Google service account key. Choose the JSON key file you downloaded from Google Cloud."
        }
    }

    private var adMobKeySentence: String {
        switch self {
        case .unauthorized:
            "Google signed Duostore out of AdMob. Connect it again."
        case .forbidden:
            "This Google account cannot read AdMob reports. Enable the AdMob API in the client’s Google Cloud "
                + "project, and sign in with an account that can see your AdMob account."
        default:
            "Google did not accept this client ID and client secret. Copy both again from your Desktop app client "
                + "on the Clients page in Google Cloud."
        }
    }

    private var revenueCatKeySentence: String {
        switch self {
        case .unauthorized:
            "RevenueCat did not accept this key. Check that it is a version 2 secret key that was not revoked, "
                + "or create a new one."
        case .forbidden:
            "RevenueCat did not accept this key for these figures. Give it read access to "
                + "charts_metrics:overview:read and project_configuration:projects:read in RevenueCat."
        default:
            "This is not a RevenueCat secret API key. Copy a version 2 secret key; it starts with sk_."
        }
    }

    /// Seconds rounded up to whole minutes, at least 1.
    private static func minutes(_ seconds: TimeInterval) -> Int {
        max(1, Int((seconds / 60).rounded(.up)))
    }
}

/// Sentences for failures around a source that are not a `SourceError` case.
public enum SourceSentence {
    public static let notAnswering = notAnswering(.appStoreConnect)
    public static let keychainRead = "Duostore could not read the key from the Keychain. Connect again."
    public static let keychainSave = "Duostore could not save the key in the Keychain."

    public static func notAnswering(_ kind: SourceKind) -> String {
        "\(kind.displayName) is not answering. Try again later."
    }

    /// A `SourceError`'s sentence for `kind`, or a `SourceFailure`'s own fixed sentence; any other error
    /// reads as "not answering", never as its description.
    public static func sentence(for error: any Error, kind: SourceKind = .appStoreConnect) -> String {
        if let failure = error as? SourceFailure {
            return failure.message
        }
        return (error as? SourceError)?.sentence(for: kind) ?? notAnswering(kind)
    }
}
