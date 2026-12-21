//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// Discord-style message search filters: From, In, Has, Mentions and Date.
///
/// The on-device index only knows message text, sender and date, so From, Date and the
/// keyword go into its query, while In, Has (link and embed) and Mentions are checked on
/// each result. Images, videos and files aren't indexed and are found by
/// ``SearchScreenMediaSearch`` instead.
nonisolated struct SearchScreenFilters: Equatable {
    var senders: [String] = []
    var roomIDs: [String] = []
    var has: [SearchScreenHasKind] = []
    var mentions: [String] = []
    var dates: [SearchScreenDateFilter] = []

    var isEmpty: Bool {
        senders.isEmpty && roomIDs.isEmpty && has.isEmpty && mentions.isEmpty && dates.isEmpty
    }

    /// Whether the search must look at media rather than (or as well as) the text index.
    var needsMediaSearch: Bool {
        has.contains { $0.isMedia }
    }

    var mediaMessageTypes: [TimelineAllowedMessageType] {
        has.flatMap(\.mediaMessageTypes)
    }
}

nonisolated enum SearchScreenHasKind: String, CaseIterable, Identifiable, Equatable {
    case image, video, link, file, embed

    var id: Self {
        self
    }

    var title: String {
        switch self {
        case .image: "Image"
        case .video: "Video"
        case .link: "Link"
        case .file: "File"
        case .embed: "Embed"
        }
    }

    var isMedia: Bool {
        mediaMessageTypes.isEmpty == false
    }

    var mediaMessageTypes: [TimelineAllowedMessageType] {
        switch self {
        case .image: [.image, .gallery]
        case .video: [.video, .gallery]
        case .file: [.file, .audio]
        case .link, .embed: []
        }
    }
}

nonisolated enum SearchScreenDateOperator: String, CaseIterable, Identifiable, Equatable {
    case before, after, on

    var id: Self {
        self
    }

    var title: String {
        switch self {
        case .before: "Before"
        case .after: "After"
        case .on: "On"
        }
    }
}

/// A date row. Before X excludes X itself and After X starts the day after X, as in Discord.
nonisolated struct SearchScreenDateFilter: Equatable, Identifiable {
    let id = UUID()
    var dateOperator: SearchScreenDateOperator
    /// Any moment on the chosen calendar day, in the user's time zone.
    var day: Date

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.dateOperator == rhs.dateOperator && lhs.day == rhs.day
    }
}

// MARK: - Query

nonisolated enum SearchScreenQueryBuilder {
    /// Builds the on-device index query: every word, any chosen sender, and the dates must match.
    static func query(term: String, filters: SearchScreenFilters, calendar: Calendar = .current) -> String {
        var clauses = words(in: term).map { "+\"\($0)\"" }

        if !filters.senders.isEmpty {
            clauses.append("+(" + filters.senders.map { "sender:\"\(escaped($0))\"" }.joined(separator: " ") + ")")
        }

        let ons = filters.dates.filter { $0.dateOperator == .on }
        for date in filters.dates where date.dateOperator != .on {
            let start = calendar.startOfDay(for: date.day)
            switch date.dateOperator {
            case .before:
                clauses.append("+date:[\(rfc3339(.distantPastIndex)) TO \(rfc3339(start))}")
            case .after:
                let next = calendar.date(byAdding: .day, value: 1, to: start) ?? start
                clauses.append("+date:[\(rfc3339(next)) TO \(rfc3339(.distantFutureIndex))}")
            case .on:
                break
            }
        }
        if !ons.isEmpty {
            let ranges = ons.map { date in
                let start = calendar.startOfDay(for: date.day)
                let next = calendar.date(byAdding: .day, value: 1, to: start) ?? start
                return "date:[\(rfc3339(start)) TO \(rfc3339(next))}"
            }
            clauses.append("+(" + ranges.joined(separator: " ") + ")")
        }

        // With no keyword, sender or date the query would match nothing: match every message instead.
        if clauses.isEmpty {
            clauses.append("+date:[\(rfc3339(.distantPastIndex)) TO \(rfc3339(.distantFutureIndex))}")
        }
        return clauses.joined(separator: " ")
    }

    /// The lower-cased words of a keyword, without the characters the index's query parser treats as syntax.
    static func words(in term: String) -> [String] {
        term.lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .map { $0.unicodeScalars.filter { !syntaxCharacters.contains($0) }.map(String.init).joined() }
            .filter { !$0.isEmpty }
    }

    // MARK: Private

    private static let syntaxCharacters = CharacterSet(charactersIn: "+-&|!(){}[]^\"~*?:\\/<>'`")

    private static func escaped(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func rfc3339(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: date)
    }
}

private nonisolated extension Date {
    static let distantPastIndex = Date(timeIntervalSince1970: 0)
    static let distantFutureIndex = Date(timeIntervalSince1970: 4_102_444_800) // 2100-01-01
}

// MARK: - Checks on results

nonisolated enum SearchScreenResultFilter {
    /// Whether a result passes the filters the index can't apply (In, Has, Mentions).
    static func matches(roomID: String,
                        body: String?,
                        formattedBodyHTML: String?,
                        isMedia: Bool,
                        filters: SearchScreenFilters) -> Bool {
        if !filters.roomIDs.isEmpty, !filters.roomIDs.contains(roomID) {
            return false
        }
        for kind in filters.has where !kind.isMedia {
            if !matches(kind, body: body, formattedBodyHTML: formattedBodyHTML, isMedia: isMedia) {
                return false
            }
        }
        if !filters.mentions.isEmpty,
           !filters.mentions.contains(where: { mentions($0, formattedBodyHTML: formattedBodyHTML) }) {
            return false
        }
        return true
    }

    static func matches(_ kind: SearchScreenHasKind, body: String?, formattedBodyHTML: String?, isMedia: Bool) -> Bool {
        switch kind {
        case .link:
            return containsLink(body ?? "") || containsLinkInHTML(formattedBodyHTML ?? "")
        case .embed:
            // A link outside code, the kind that gets a preview card.
            guard !isMedia else { return false }
            if let html = formattedBodyHTML, !html.isEmpty {
                let withoutCode = html.replacingOccurrences(of: #"<(code|pre)[\s>][\s\S]*?</\1>"#,
                                                            with: "",
                                                            options: [.regularExpression, .caseInsensitive])
                return containsLinkInHTML(withoutCode) || containsLink(withoutCode)
            }
            let withoutCode = (body ?? "").replacingOccurrences(of: #"```[\s\S]*?```|`[^`]*`"#,
                                                                with: "",
                                                                options: .regularExpression)
            return containsLink(withoutCode)
        case .image, .video, .file:
            return isMedia
        }
    }

    static func mentions(_ userID: String, formattedBodyHTML: String?) -> Bool {
        guard let html = formattedBodyHTML, !html.isEmpty else { return false }
        let encoded = userID.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? userID
        let candidates = [userID, encoded, encoded.replacingOccurrences(of: "%2E", with: ".")]
        return candidates.contains { candidate in
            let pattern = "matrix\\.to/#/" + NSRegularExpression.escapedPattern(for: candidate) + "([\"'?/]|$)"
            return html.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }

    private static func containsLink(_ text: String) -> Bool {
        text.range(of: #"\bhttps?://[^\s<>"')]+"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func containsLinkInHTML(_ html: String) -> Bool {
        // Mention pills are matrix.to links too, but they aren't links the user shared.
        html.range(of: #"href\s*=\s*["']https?://(?!matrix\.to/)"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
}

// MARK: - Chip labels

nonisolated enum SearchScreenFilterLabels {
    static func dates(_ dates: [SearchScreenDateFilter], now: Date = .now, calendar: Calendar = .current) -> String {
        if dates.count == 1, let date = dates.first {
            return "\(date.dateOperator.title) \(shortDay(date.day, now: now, calendar: calendar))"
        }
        if dates.count == 2,
           let after = dates.first(where: { $0.dateOperator == .after }),
           let before = dates.first(where: { $0.dateOperator == .before }) {
            return "\(shortDay(after.day, now: now, calendar: calendar)) – \(shortDay(before.day, now: now, calendar: calendar))"
        }
        return "\(dates.count) dates"
    }

    static func shortDay(_ day: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let sameYear = calendar.component(.year, from: day) == calendar.component(.year, from: now)
        var style = Date.FormatStyle(date: .omitted, time: .omitted).month(.abbreviated).day()
        if !sameYear {
            style = style.year()
        }
        return day.formatted(style)
    }

    static func firstNames(_ names: [String]) -> String {
        names.map { $0.split(separator: " ").first.map(String.init) ?? $0 }.joined(separator: ", ")
    }
}
