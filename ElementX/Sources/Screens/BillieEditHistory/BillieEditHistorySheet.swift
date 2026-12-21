//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

/// One version of an edited message.
struct BillieEditVersion: Identifiable, Hashable {
    let id: String
    let senderID: String
    let date: Date
    let body: String
    let isOriginal: Bool
}

/// A request to show a message's edit history, presented above the timeline.
struct BillieEditHistoryRequest: Identifiable {
    let id = UUID()
    let load: () async -> [BillieEditVersion]
}

/// Lets the timeline's menu ask for sheets the timeline view presents.
@Observable
final class BillieTimelineSheets {
    static let shared = BillieTimelineSheets()
    var editHistory: BillieEditHistoryRequest?
}

/// Billie Chat's edit history: each version with what changed from the one before (added words green, removed struck through).
struct BillieEditHistorySheet: View {
    let request: BillieEditHistoryRequest
    @State private var versions: [BillieEditVersion]?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let versions {
                    if versions.isEmpty {
                        Text("The edit history couldn't be loaded.")
                            .foregroundStyle(.compound.textSecondary)
                    } else {
                        List {
                            ForEach(Array(versions.enumerated().reversed()), id: \.element.id) { index, version in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(version.isOriginal ? "Original · \(version.date.formatted(date: .abbreviated, time: .shortened))"
                                        : "Edited · \(version.date.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.compound.bodySMSemibold)
                                        .foregroundStyle(.compound.textSecondary)
                                    Text(index == 0 ? AttributedString(version.body) : Self.diff(from: versions[index - 1].body, to: version.body))
                                        .font(.compound.bodyLG)
                                        .textSelection(.enabled)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("Edit history")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.actionDone) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task { versions = await request.load() }
    }

    /// A word-level diff: inserted words green, removed words red and struck through.
    static func diff(from old: String, to new: String) -> AttributedString {
        let oldWords = tokens(old)
        let newWords = tokens(new)
        let difference = newWords.difference(from: oldWords)
        let removalOffsets = difference.removals.compactMap { change -> Int? in
            if case let .remove(offset, _, _) = change { offset } else { nil }
        }
        var removedAt = [Int: [String]]()
        var inserted = Set<Int>()
        for change in difference {
            switch change {
            case let .remove(offset, element, _):
                // Show a removed word before the new word that took its place.
                let position = offset - removalOffsets.filter { $0 < offset }.count
                removedAt[position, default: []].append(element)
            case let .insert(offset, _, _):
                inserted.insert(offset)
            }
        }

        var result = AttributedString()
        var keptIndex = 0
        for (index, word) in newWords.enumerated() {
            // Removed words go just before whatever now sits in their place.
            appendRemoved(removedAt.removeValue(forKey: keptIndex), to: &result)
            if !inserted.contains(index) {
                keptIndex += 1
            }
            var piece = AttributedString(word)
            if inserted.contains(index) {
                piece.foregroundColor = .compound.textSuccessPrimary
                piece.backgroundColor = Color.compound.textSuccessPrimary.opacity(0.12)
            }
            result += piece
        }
        appendRemoved(removedAt.removeValue(forKey: keptIndex), to: &result)
        return result
    }

    private static func appendRemoved(_ words: [String]?, to result: inout AttributedString) {
        guard let words else { return }
        for word in words {
            var piece = AttributedString(word)
            piece.foregroundColor = .compound.textCriticalPrimary
            piece.strikethroughStyle = .single
            result += piece
        }
    }

    /// Words with their trailing spaces, so joining them gives back the text.
    private static func tokens(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        for character in text {
            current.append(character)
            if character.isWhitespace {
                tokens.append(current)
                current = ""
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }
}
