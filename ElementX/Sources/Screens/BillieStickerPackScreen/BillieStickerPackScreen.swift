//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

/// Your personal stickers and emoji (`im.ponies.user_emotes`, shared with Billie Chat): rename, switch between sticker and emoji, remove.
struct BillieStickerPackScreen: View {
    let mediaProvider: MediaProviderProtocol?
    /// Shown inside the settings window rather than as its own sheet.
    var isEmbedded = false
    @State private var model = BillieStickerPackModel()
    @State private var renaming: BillieStickerPackModel.Item?
    @State private var newShortcode = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        BillieEmbeddedPage(isEmbedded: isEmbedded) {
            content
                .navigationTitle("My stickers & emoji")
                .billiePageTitle()
                .toolbar {
                    if !isEmbedded {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(L10n.actionDone) { dismiss() }
                        }
                    }
                }
                .task { await model.load() }
                .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                    TextField("Shortcode", text: $newShortcode)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button(L10n.actionCancel, role: .cancel) { renaming = nil }
                    Button(L10n.actionSave) {
                        if let item = renaming {
                            Task { await model.rename(item, to: newShortcode) }
                        }
                        renaming = nil
                    }
                } message: {
                    Text("Type it between colons in a message, like :\(newShortcode.isEmpty ? "name" : newShortcode):")
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.items.isEmpty {
            VStack(spacing: 12) {
                if model.isLoading {
                    ProgressView()
                } else {
                    CompoundIcon(\.sticker, size: .medium, relativeTo: .compound.headingMD)
                        .foregroundStyle(.compound.iconSecondary)
                    Text("No stickers yet")
                        .font(.compound.headingSMSemibold)
                    Text("Long-press a sticker in a chat and choose Steal sticker to add it here.")
                        .font(.compound.bodyMD)
                        .foregroundStyle(.compound.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(model.items) { item in
                    HStack(spacing: 12) {
                        if let url = URL(string: item.url), let source = try? MediaSourceProxy(url: url, mimeType: item.mimeType) {
                            LoadableImage(mediaSource: source, mediaProvider: mediaProvider,
                                          transformer: { $0.scaledToFit() }, placeholder: { Color.compound.bgSubtleSecondary })
                                .frame(width: 48, height: 48)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(":\(item.shortcode):")
                                .font(.compound.bodyLGSemibold)
                                .foregroundStyle(.compound.textPrimary)
                            Text(item.usageLabel)
                                .font(.compound.bodySM)
                                .foregroundStyle(.compound.textSecondary)
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            Task { await model.remove(item) }
                        } label: {
                            Label(L10n.actionRemove, icon: \.delete)
                        }
                    }
                    .contextMenu {
                        Button {
                            newShortcode = item.shortcode
                            renaming = item
                        } label: { Label("Rename", icon: \.edit) }
                        Button {
                            Task { await model.toggle(item, usage: "sticker") }
                        } label: {
                            Label(item.usage.contains("sticker") ? "Don't use as sticker" : "Use as sticker", icon: \.sticker)
                        }
                        Button {
                            Task { await model.toggle(item, usage: "emoticon") }
                        } label: {
                            Label(item.usage.contains("emoticon") ? "Don't use as emoji" : "Use as emoji", icon: \.reaction)
                        }
                        Button(role: .destructive) {
                            Task { await model.remove(item) }
                        } label: { Label(L10n.actionRemove, icon: \.delete) }
                    }
                }
            }
            .listStyle(.plain)
        }
    }
}

@Observable
final class BillieStickerPackModel {
    struct Item: Identifiable, Hashable {
        let shortcode: String
        let url: String
        let mimeType: String?
        let usage: [String]
        var id: String { shortcode }

        var usageLabel: String {
            switch (usage.contains("sticker"), usage.contains("emoticon")) {
            case (true, true): "Sticker and emoji"
            case (false, true): "Emoji"
            default: "Sticker"
            }
        }
    }

    private(set) var items: [Item] = []
    private(set) var isLoading = false

    func load() async {
        isLoading = true
        defer { isLoading = false }
        items = Self.items(from: await BillieAccount.shared.accountDataObject(BillieStickerPack.userPackType))
    }

    func remove(_ item: Item) async {
        await update { images in images[item.shortcode] = nil }
    }

    func rename(_ item: Item, to shortcode: String) async {
        let cleaned = Self.cleanShortcode(shortcode)
        guard !cleaned.isEmpty, cleaned != item.shortcode else { return }
        await update { images in
            guard images[cleaned] == nil, let image = images[item.shortcode] else { return }
            images[item.shortcode] = nil
            images[cleaned] = image
        }
    }

    func toggle(_ item: Item, usage: String) async {
        await update { images in
            guard var image = images[item.shortcode] as? [String: Any] else { return }
            var usages = image["usage"] as? [String] ?? ["sticker", "emoticon"]
            if usages.contains(usage) { usages.removeAll { $0 == usage } } else { usages.append(usage) }
            guard !usages.isEmpty else { return }
            image["usage"] = usages
            images[item.shortcode] = image
        }
    }

    private func update(_ change: (inout [String: Any]) -> Void) async {
        var pack = await BillieAccount.shared.accountDataObject(BillieStickerPack.userPackType) ?? [:]
        var images = pack["images"] as? [String: Any] ?? [:]
        change(&images)
        pack["images"] = images
        if await BillieAccount.shared.setAccountData(BillieStickerPack.userPackType, object: pack) {
            items = Self.items(from: pack)
        }
    }

    static func items(from pack: [String: Any]?) -> [Item] {
        let images = pack?["images"] as? [String: Any] ?? [:]
        // An image without usage counts as both, as in MSC2545.
        let packUsage = (pack?["pack"] as? [String: Any])?["usage"] as? [String]
        return images.compactMap { shortcode, value -> Item? in
            guard let image = value as? [String: Any], let url = image["url"] as? String else { return nil }
            let usage = image["usage"] as? [String] ?? packUsage ?? ["sticker", "emoticon"]
            return Item(shortcode: shortcode, url: url, mimeType: (image["info"] as? [String: Any])?["mimetype"] as? String, usage: usage)
        }
        .sorted { $0.shortcode.localizedCaseInsensitiveCompare($1.shortcode) == .orderedAscending }
    }

    static func cleanShortcode(_ text: String) -> String {
        String(text.trimmingCharacters(in: CharacterSet(charactersIn: ": ")).filter { $0.isLetter || $0.isNumber || "_-+".contains($0) })
    }
}
