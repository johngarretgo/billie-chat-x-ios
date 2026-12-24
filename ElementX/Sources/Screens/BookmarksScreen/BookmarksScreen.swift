//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

/// Billie Chat X: the saved messages, shared with Billie Chat. Tapping one opens it in its chat.
struct BookmarksScreen: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    
    private let store = BookmarkStore.shared
    /// Text of bookmarked messages from encrypted chats (saved without a preview), decrypted on this device.
    @State private var decryptedBodies: [String: String] = [:]
    @State private var undecryptable: Set<String> = []
    /// Shown inside the Inbox rather than as its own sheet.
    var isEmbedded = false
    
    var body: some View {
        if isEmbedded {
            content
                .task { await store.reload() }
        } else {
            sheet
        }
    }
    
    private var sheet: some View {
        NavigationStack {
            content
                .navigationTitle("Bookmarks")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.actionDone) { dismiss() }
                    }
                }
                .task { await store.reload() }
        }
    }
    
    @ViewBuilder
    private var content: some View {
        if store.bookmarks.isEmpty {
            VStack(spacing: 12) {
                if store.isLoading {
                    ProgressView()
                } else {
                    CompoundIcon(\.favourite, size: .medium, relativeTo: .compound.headingMD)
                        .foregroundStyle(.compound.iconSecondary)
                    Text("No bookmarks yet")
                        .font(.compound.headingSMSemibold)
                    Text("Long-press a message and choose Bookmark to save it here.")
                        .font(.compound.bodyMD)
                        .foregroundStyle(.compound.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(store.bookmarks) { bookmark in
                    Button { open(bookmark) } label: { row(bookmark) }
                        .swipeActions {
                            Button(role: .destructive) {
                                Task { _ = await store.remove(roomID: bookmark.room_id, eventID: bookmark.event_id) }
                            } label: {
                                Label(L10n.actionRemove, icon: \.delete)
                            }
                        }
                }
            }
            .listStyle(.plain)
            .task(id: store.bookmarks.map(\.id)) { await decryptPreviews() }
        }
    }
    
    private func row(_ bookmark: BookmarkStore.Bookmark) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(bookmark.room_name ?? bookmark.room_id)
                    .font(.compound.bodyMDSemibold)
                    .foregroundStyle(.compound.textPrimary)
                    .lineLimit(1)
                Spacer()
                Text(Date(timeIntervalSince1970: bookmark.event_ts / 1000).formatted(date: .abbreviated, time: .shortened))
                    .font(.compound.bodySM)
                    .foregroundStyle(.compound.textSecondary)
            }
            if let sender = bookmark.sender {
                Text(sender)
                    .font(.compound.bodySM)
                    .foregroundStyle(.compound.textSecondary)
                    .lineLimit(1)
            }
            let body = bookmark.body_preview ?? decryptedBodies[bookmark.id]
            Text(body ?? (undecryptable.contains(bookmark.id) ? "Encrypted message — open to read" : "Decrypting…"))
                .font(.compound.bodyMD)
                .foregroundStyle(body == nil ? .compound.textSecondary : .compound.textPrimary)
                .lineLimit(3)
        }
        .padding(.vertical, 4)
    }
    
    private func decryptPreviews() async {
        for bookmark in store.bookmarks where bookmark.body_preview == nil && decryptedBodies[bookmark.id] == nil {
            guard !Task.isCancelled else { return }
            if let roomProxy = await BillieAccount.shared.room(bookmark.room_id),
               case let .success(event) = await roomProxy.loadOrFetchEventDetails(for: bookmark.event_id),
               let body = BillieMentions.body(of: event) {
                decryptedBodies[bookmark.id] = body
            } else {
                undecryptable.insert(bookmark.id)
            }
        }
    }
    
    private func open(_ bookmark: BookmarkStore.Bookmark) {
        let roomID = bookmark.room_id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? bookmark.room_id
        let eventID = bookmark.event_id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? bookmark.event_id
        guard let url = URL(string: "https://matrix.to/#/\(roomID)/\(eventID)") else { return }
        dismiss()
        openURL(url)
    }
}
