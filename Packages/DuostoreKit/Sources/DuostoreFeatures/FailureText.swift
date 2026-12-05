import DuostoreCore
import os

/// What was being done when something failed. Picks the sentence a person reads.
public enum FailedWork: String, Sendable {
    case refresh
    case apps
    case paletteReviews
    case savedReplies
    case pins
}

/// The one place that turns an error into text for the screen.
///
/// The sentences are fixed: an error's own description can hold a request URL, an account id or a
/// response body, so it never reaches the UI. It goes only to the unified log, marked private, which
/// needs no UI import.
public enum FailureText {
    public static func sentence(for error: any Error, while work: FailedWork) -> String {
        log.error("\(work.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .private)")
        // A source's failure is already the sentence to show; it carries nothing else.
        if let failure = error as? SourceFailure, work == .refresh {
            return failure.message
        }
        if case RepositoryError.unknownApp = error, work == .pins {
            return "An app in this list is no longer available. Try again."
        }
        return sentence(for: work)
    }

    /// The fixed sentence for `work`, without logging.
    public static func sentence(for work: FailedWork) -> String {
        switch work {
        case .refresh: "The last refresh did not finish. Try again."
        case .apps: "Couldn't load your apps."
        case .paletteReviews: "Couldn't load reviews"
        case .savedReplies: "Couldn't load saved replies."
        case .pins: "Couldn't save the pinned apps. Try again."
        }
    }

    private static let log = Logger(subsystem: "com.nothingfancylab.duostore", category: "failures")
}
