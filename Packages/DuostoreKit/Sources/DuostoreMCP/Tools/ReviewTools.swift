import DuostoreCore
import Foundation

/// The parameters of `list_reviews`, read and checked.
private struct ReviewListing {
    let app: AppSummary?
    let store: StoreFilter
    let stars: [Int]?
    let replyState: String
    let limit: Int
    let offset: Int

    var query: ReviewQuery {
        ReviewQuery(store: store, view: replyState == "needsReply" ? .needsReply : .all, app: app?.id)
    }

    /// Core's views cannot ask for replied-only or a star filter, so those are applied here.
    var filtersHere: Bool {
        stars != nil || replyState == "replied"
    }

    func keeps(_ review: Review) -> Bool {
        if replyState == "replied", review.state != .replied {
            return false
        }
        return stars.map { $0.contains(review.stars) } ?? true
    }

    var summary: String {
        var parts =
            [["needsReply": "Needs reply", "replied": "Replied", "any": "Any reply state"][replyState] ?? replyState]
        if let stars {
            parts.append("stars " + stars.map(String.init).joined(separator: ", "))
        }
        if case let .only(only) = store {
            parts.append(only.displayName)
        }
        parts.append(app?.name ?? "all apps")
        return parts.joined(separator: ", ")
    }
}

extension ToolRouter {
    func listReviews(_ args: Arguments) async throws -> ToolResult {
        let listing = try await readListing(args)
        let page: [Review]
        let total: Int
        if listing.filtersHere {
            let matches = try await repositories.reviews.reviews(listing.query).filter(listing.keeps)
            total = matches.count
            page = Array(matches.dropFirst(listing.offset).prefix(listing.limit))
        } else {
            total = try await repositories.reviews.reviewFacets(listing.query).total
            var paged = listing.query
            paged.limit = listing.limit
            paged.offset = listing.offset
            page = try await repositories.reviews.reviews(paged)
        }
        let next = listing.offset + page.count
        let data: JSONValue = [
            "reviews": .array(page.map(Encode.review)),
            "total": .int(total),
            "limit": .int(listing.limit),
            "offset": .int(listing.offset),
            "nextOffset": next < total && !page.isEmpty ? .int(next) : .null
        ]
        return ToolResult(
            data: data, summary: "\(listing.summary) · \(plural(page.count, "result"))", untrusted: true
        )
    }

    private func readListing(_ args: Arguments) async throws -> ReviewListing {
        let appId = try args.string("appId")
        let store = try args.store()
        let stars = try args.intList("stars", limits: 1 ... 5)
        let state = try args.choice("replyState", ["needsReply", "replied", "any"])
        let limit = try args.int("limit", default: 50, limits: 1 ... 200)
        let offset = try args.int("offset", default: 0, limits: 0 ... Int(Int32.max))
        var app: AppSummary?
        if let appId {
            app = try await repositories.apps.apps().first { $0.id.rawValue == appId }
            if app == nil {
                throw ToolFailure(Message.unknownApp)
            }
        }
        return ReviewListing(app: app, store: store, stars: stars, replyState: state, limit: limit, offset: offset)
    }

    func replyToReview(_ args: Arguments) async throws -> ToolResult {
        let reviewId = try args.requiredString("reviewId")
        let text = try args.requiredString("text")
        do {
            let review = try await repositories.reviews.sendReply(text, to: ReviewID(rawValue: reviewId))
            return ToolResult(
                data: ["review": Encode.review(review)], summary: "Reply sent", untrusted: true, wrote: true
            )
        } catch ReplyError.empty {
            throw ToolFailure("The reply is empty.")
        } catch let ReplyError.tooLong(limit) {
            throw ToolFailure("The reply is longer than \(limit) characters.")
        } catch ReplyError.unknownReview {
            throw ToolFailure("Unknown review.")
        } catch ReplyError.readOnly {
            throw ToolFailure(Message.readOnly, refused: true, summary: "Replies are read-only")
        } catch let failure as SourceFailure {
            // A fixed sentence from the source; never a response detail.
            throw ToolFailure(failure.message)
        }
    }
}
