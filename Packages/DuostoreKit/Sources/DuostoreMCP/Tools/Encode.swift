import DuostoreCore
import Foundation

/// Core values as JSON. Money and counts are raw numbers with a currency code; dates are ISO 8601;
/// a value the source did not give is null with a reason.
enum Encode {
    static func date(_ date: Date) -> JSONValue {
        .string(date.formatted(.iso8601))
    }

    /// The UTC calendar day only, as "2026-12-01".
    static func day(_ date: Date) -> JSONValue {
        .string(date.formatted(.iso8601.year().month().day()))
    }

    static func money(_ money: Money) -> JSONValue {
        [
            // Through the decimal's text, so 608.84 stays 608.84 instead of 608.8399999999999.
            "amount": .number(finite: Double("\(money.amount)") ?? NSDecimalNumber(decimal: money.amount).doubleValue),
            "currency": .string(money.currencyCode)
        ]
    }

    static func level(_ level: StatusLevel) -> JSONValue {
        switch level {
        case .ok: "ok"
        case .warning: "warning"
        case .problem: "problem"
        case .inactive: "inactive"
        }
    }

    static func releaseStatus(_ status: ReleaseStatus) -> JSONValue {
        switch status {
        case .live: "live"
        case .waitingForReview: "waitingForReview"
        case .inReview: "inReview"
        case .rejected: "rejected"
        case .draft: "draft"
        }
    }

    /// `{"value": …}`, or `{"value": null, "reason": "not_connected", "source": …}`, or a `waiting` reason.
    static func availability<Value>(_ availability: Availability<Value>, _ map: (Value) -> JSONValue) -> JSONValue {
        switch availability {
        case let .value(value):
            ["value": map(value)]
        case let .notConnected(kind):
            ["value": .null, "reason": "not_connected", "source": .string(kind.rawValue)]
        case let .notAvailable(kind):
            ["value": .null, "reason": "not_available_from_source", "source": .string(kind.rawValue)]
        case let .waiting(note):
            ["value": .null, "reason": "waiting", "note": .string(note)]
        }
    }

    /// A value that does not apply (as opposed to one the source did not give).
    static let notApplicable: JSONValue = ["value": .null, "reason": "not_applicable"]

    static func number(_ value: Double) -> JSONValue {
        .number(finite: value)
    }

    static func days(_ values: [DayValue]) -> JSONValue {
        .array(values.map { ["day": date($0.day), "value": number($0.value)] })
    }

    static func app(_ app: AppSummary) -> JSONValue {
        let status = app.worstStatus
        return [
            "id": .string(app.id.rawValue),
            "name": .string(app.name),
            "stores": .array(app.stores.map { .string($0.rawValue) }),
            "listings": .array(app.listings.map { listing in
                [
                    "store": .string(listing.store.rawValue),
                    "version": .string(listing.version),
                    "status": releaseStatus(listing.status),
                    "statusLabel": .string(listing.status.label)
                ]
            }),
            "status": ["level": level(status.level), "sentence": .string(status.sentence)],
            "isPinned": .bool(app.isPinned)
        ]
    }

    /// `{"state": "waiting", "sentence": …, "requested": day or null, "through": day or null, "canRequest": …}`.
    static func analytics(_ state: AnalyticsState) -> JSONValue {
        var requested: JSONValue = .null
        var through: JSONValue = .null
        if case let .waiting(day?) = state {
            requested = Encode.day(day)
        }
        if case let .loaded(day) = state {
            through = Encode.day(day)
        }
        return [
            "state": .string(state.argumentName),
            "sentence": .string(state.sentence),
            "requested": requested,
            "through": through,
            "canRequest": .bool(state.canRequest)
        ]
    }

    static func review(_ review: Review) -> JSONValue {
        var reply: JSONValue = .null
        if let sent = review.reply {
            reply = [
                "text": .string(sent.text),
                "date": date(sent.date),
                "viaMCP": .bool(sent.viaMCP),
                "client": .optional(sent.mcpClient)
            ]
        }
        return [
            "id": .string(review.id.rawValue),
            "appId": .string(review.app.rawValue),
            "store": .string(review.store.rawValue),
            "version": .optional(review.version),
            "country": .string(review.country),
            "language": .optional(review.language),
            "stars": .int(review.stars),
            "author": .string(review.author),
            "date": date(review.date),
            "title": .optional(review.title),
            "body": .string(review.body),
            "translation": .optional(review.translation),
            "state": review.state == .needsReply ? "needsReply" : "replied",
            "reply": reply
        ]
    }
}
