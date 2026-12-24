//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

/// Extra rows while searching the chat list (as in Billie Chat's quick search): search messages, and people from the user directory.
struct BillieQuickSearchRows: View {
    struct Person: Identifiable, Hashable {
        let id: String
        let displayName: String?
        let avatarURL: URL?
    }

    let query: String
    let mediaProvider: MediaProviderProtocol?
    @State private var people: [Person] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                BillieQuickSearch.searchMessages(for: query)
            } label: {
                HStack(spacing: 12) {
                    CompoundIcon(\.search)
                        .foregroundStyle(.compound.iconSecondary)
                        .frame(width: 32)
                    Text("Search messages for “\(query)”")
                        .font(.compound.bodyLG)
                        .foregroundStyle(.compound.textPrimary)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !people.isEmpty {
                Text("People")
                    .font(.compound.bodySMSemibold)
                    .foregroundStyle(.compound.textSecondary)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                ForEach(people) { person in
                    Button {
                        BillieRouter.open(.userProfile(userID: person.id))
                    } label: {
                        HStack(spacing: 12) {
                            LoadableAvatarImage(url: person.avatarURL,
                                                name: person.displayName,
                                                contentID: person.id,
                                                avatarSize: .user(on: .startChat),
                                                mediaProvider: mediaProvider)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(person.displayName ?? person.id)
                                    .font(.compound.bodyLG)
                                    .foregroundStyle(.compound.textPrimary)
                                    .lineLimit(1)
                                if person.displayName != nil {
                                    Text(person.id)
                                        .font(.compound.bodySM)
                                        .foregroundStyle(.compound.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Text("Chats")
                .font(.compound.bodySMSemibold)
                .foregroundStyle(.compound.textSecondary)
                .padding(.horizontal, 16)
                .padding(.top, 8)
        }
        .task(id: query) {
            // Debounce typing before asking the server.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            people = await BillieQuickSearch.people(matching: query)
        }
    }
}

enum BillieQuickSearch {
    static func searchMessages(for query: String, inRoomID roomID: String? = nil) {
        var userInfo: [String: Any] = ["query": query]
        if let roomID { userInfo["roomID"] = roomID }
        NotificationCenter.default.post(name: .billieSearchMessages, object: nil, userInfo: userInfo)
    }
    
    /// The chat a search was narrowed to, if any (the chat header's search button on the Mac).
    static func roomID(from notification: Notification) -> String? {
        notification.userInfo?["roomID"] as? String
    }

    static func query(from notification: Notification) -> String? {
        notification.userInfo?["query"] as? String
    }

    /// Up to 5 people from the homeserver's user directory (people you share a chat with, or everyone on the server, as it allows).
    static func people(matching query: String) async -> [BillieQuickSearchRows.Person] {
        let term = query.trimmingCharacters(in: .whitespaces)
        guard term.count >= 2,
              let result = await BillieAccount.shared.clientAPI("POST", "/_matrix/client/v3/user_directory/search",
                                                                body: ["search_term": term, "limit": 5]),
              result.status == 200 else {
            return []
        }
        return parse(result.json, excluding: BillieAccount.shared.userID)
    }

    static func parse(_ json: [String: Any]?, excluding ownUserID: String?) -> [BillieQuickSearchRows.Person] {
        let results = json?["results"] as? [[String: Any]] ?? []
        return results.compactMap { entry in
            guard let userID = entry["user_id"] as? String, userID != ownUserID else { return nil }
            let name = (entry["display_name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return .init(id: userID, displayName: name, avatarURL: (entry["avatar_url"] as? String).flatMap(URL.init(string:)))
        }
    }
}

extension Notification.Name {
    static let billieSearchMessages = Notification.Name("billieSearchMessages")
}
