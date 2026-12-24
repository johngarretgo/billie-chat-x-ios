//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

enum BillieExpressionTab: String, CaseIterable, Identifiable {
    case emoji, sticker, gif

    var id: String { rawValue }

    var title: String {
        switch self {
        case .emoji: "Emoji"
        case .sticker: "Sticker"
        case .gif: "GIF"
        }
    }
}

/// Billie Chat's Emoji / Sticker / GIF picker: text tabs with an underline, a category row, an outlined search
/// field and roomy grids. On the Mac it's a panel beside the message bar, so typing continues while it's open.
struct BillieExpressionSheet: View {
    @State private var model: BillieExpressionModel
    @State private var tab: BillieExpressionTab
    @State private var query = ""
    @State private var visibleCategory: String?
    @Environment(\.dismiss) private var dismiss

    let mediaProvider: MediaProviderProtocol?
    /// A panel (Mac) rather than a sheet: no detents, and closing goes through `onClose`.
    let isPanel: Bool
    let onInsertText: (String) -> Void
    let onInsertCustomEmoji: (BillieCustomEmoji.Entry) -> Void
    let onSendSticker: (BillieStickerChoice) -> Void
    let onSendGIF: (BillieGIF) -> Void
    let onClose: (() -> Void)?

    static let accent = Color(red: 0.2, green: 0.42, blue: 0.92)
    private static let billieCategoryID = "billie"

    init(tab: BillieExpressionTab,
         emojiProvider: EmojiProviderProtocol?,
         imagePackProvider: ImagePackProviderProtocol?,
         mediaProvider: MediaProviderProtocol?,
         isPanel: Bool = false,
         onInsertText: @escaping (String) -> Void,
         onInsertCustomEmoji: @escaping (BillieCustomEmoji.Entry) -> Void,
         onSendSticker: @escaping (BillieStickerChoice) -> Void,
         onSendGIF: @escaping (BillieGIF) -> Void,
         onClose: (() -> Void)? = nil) {
        _tab = State(initialValue: tab)
        _model = State(initialValue: BillieExpressionModel(emojiProvider: emojiProvider, imagePackProvider: imagePackProvider))
        self.mediaProvider = mediaProvider
        self.isPanel = isPanel
        self.onInsertText = onInsertText
        self.onInsertCustomEmoji = onInsertCustomEmoji
        self.onSendSticker = onSendSticker
        self.onSendGIF = onSendGIF
        self.onClose = onClose
    }

    var body: some View {
        if isPanel {
            content
        } else {
            content
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    private var content: some View {
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                tabBar
                Divider()
                if tab == .emoji, query.isEmpty {
                    categoryBar(proxy: proxy)
                    Divider()
                }
                searchField
                ScrollView {
                    switch tab {
                    case .emoji: emojiContent
                    case .sticker: stickerContent
                    case .gif: gifContent
                    }
                }
                .scrollDismissesKeyboard(.immediately)
            }
        }
        .background(Color.compound.bgCanvasDefault)
        .task { await model.load() }
        .task(id: query) {
            await model.search(query)
        }
        .onChange(of: tab) {
            query = ""
        }
    }

    private func close() {
        if let onClose { onClose() } else { dismiss() }
    }

    // MARK: - Header

    private var tabBar: some View {
        HStack(spacing: 24) {
            ForEach(BillieExpressionTab.allCases) { item in
                Button {
                    tab = item
                } label: {
                    Text(item.title)
                        .font(.compound.bodyLGSemibold)
                        .foregroundStyle(tab == item ? .compound.textPrimary : .compound.textSecondary)
                        .padding(.top, 14)
                        .padding(.bottom, 10)
                        .overlay(alignment: .bottom) {
                            if tab == item {
                                Capsule()
                                    .fill(Self.accent)
                                    .frame(height: 2.5)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Button(action: close) {
                CompoundIcon(\.close, size: .small, relativeTo: .compound.bodyLG)
                    .foregroundStyle(.compound.iconPrimary)
                    .padding(6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.actionClose)
            .help(L10n.actionClose)
        }
        .padding(.horizontal, 18)
    }

    private func categoryBar(proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 0) {
            ForEach(categoryShortcuts, id: \.id) { shortcut in
                Button {
                    visibleCategory = shortcut.id
                    withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(shortcut.id, anchor: .top) }
                } label: {
                    shortcut.icon
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .padding(.vertical, 6)
                        .overlay(alignment: .bottom) {
                            if visibleCategory == shortcut.id {
                                Capsule().fill(Self.accent).frame(height: 2.5).padding(.horizontal, 6)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(shortcut.name)
            }
        }
        .padding(.horizontal, 10)
    }

    private struct CategoryShortcut {
        let id: String
        let name: String
        let icon: AnyView
    }

    private var categoryShortcuts: [CategoryShortcut] {
        var shortcuts = [CategoryShortcut]()
        let emojiIcons = ["people": "😀", "nature": "🐕", "foods": "🍎", "activity": "⚽️", "places": "🚗",
                          "objects": "💡", "symbols": "⁉️", "flags": "🏁"]
        for category in model.emojiCategories {
            if category.id == EmojiCategory.frequentlyUsedCategoryIdentifier {
                shortcuts.append(.init(id: category.id, name: L10n.commonFrequentlyUsed,
                                       icon: AnyView(CompoundIcon(\.history, size: .medium, relativeTo: .compound.bodyLG)
                                           .foregroundStyle(.compound.iconSecondary))))
            }
        }
        if let first = BillieImages.emojis.first {
            shortcuts.append(.init(id: Self.billieCategoryID, name: "billie-emojis",
                                   icon: AnyView(BillieLocalImage(image: first).frame(width: 26, height: 26))))
        }
        for category in model.emojiCategories where category.id != EmojiCategory.frequentlyUsedCategoryIdentifier {
            guard let symbol = emojiIcons[category.id] else { continue }
            shortcuts.append(.init(id: category.id,
                                   name: ExpressionPickerEmojiCategoryViewData(id: category.id, emojis: []).name,
                                   icon: AnyView(Text(symbol).font(.system(size: 22)))))
        }
        return shortcuts
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            TextField(searchPrompt, text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if query.isEmpty {
                CompoundIcon(\.search, size: .small, relativeTo: .compound.bodyLG)
                    .foregroundStyle(.compound.iconSecondary)
            } else {
                Button { query = "" } label: {
                    CompoundIcon(\.close, size: .small, relativeTo: .compound.bodyLG)
                        .foregroundStyle(.compound.iconSecondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.compound.bgCanvasDefault))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.compound.borderInteractiveSecondary, lineWidth: 2))
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var searchPrompt: String {
        switch tab {
        case .emoji: "Search"
        case .sticker: "Search stickers"
        case .gif: "Search Klipy"
        }
    }

    // MARK: - Emoji

    private var emojiColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 42), spacing: 4)]
    }

    private var emojiContent: some View {
        LazyVStack(alignment: .leading, spacing: 4) {
            let categories = model.emojiCategories
            if let frequent = categories.first(where: { $0.id == EmojiCategory.frequentlyUsedCategoryIdentifier }) {
                emojiSection(frequent)
            }

            let billie = model.billieEmojis(matching: query)
            if !billie.isEmpty {
                header("billie-emojis").id(Self.billieCategoryID)
                LazyVGrid(columns: emojiColumns, spacing: 4) {
                    ForEach(billie) { image in
                        BillieHoverCell(help: image.body) {
                            onInsertCustomEmoji(.init(shortcode: image.shortcode, body: image.body, source: .billie(image)))
                        } label: {
                            BillieLocalImage(image: image).frame(width: 34, height: 34)
                        }
                        .accessibilityLabel(image.body)
                    }
                }
            }

            ForEach(model.emoticonPacks(matching: query)) { pack in
                header(pack.displayName ?? L10n.a11yCustomEmoji)
                LazyVGrid(columns: emojiColumns, spacing: 4) {
                    ForEach(pack.images, id: \.shortcode) { image in
                        BillieHoverCell(help: image.body) {
                            onInsertCustomEmoji(.init(shortcode: image.shortcode, body: image.body, source: .pack(image.mediaSource)))
                        } label: {
                            LoadableImage(mediaSource: image.mediaSource, mediaProvider: mediaProvider,
                                          transformer: { $0.scaledToFit() }, placeholder: { Color.clear })
                                .frame(width: 34, height: 34)
                        }
                        .accessibilityLabel(image.body)
                    }
                }
            }

            ForEach(categories.filter { $0.id != EmojiCategory.frequentlyUsedCategoryIdentifier }, id: \.id) { category in
                emojiSection(category)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 20)
    }

    @ViewBuilder
    private func emojiSection(_ category: EmojiCategory) -> some View {
        header(ExpressionPickerEmojiCategoryViewData(id: category.id, emojis: []).name).id(category.id)
        LazyVGrid(columns: emojiColumns, spacing: 4) {
            ForEach(category.emojis, id: \.id) { emoji in
                BillieHoverCell(help: emoji.label) {
                    model.markUsed(emoji.unicode)
                    onInsertText(emoji.unicode)
                } label: {
                    Text(emoji.unicode).font(.system(size: 28))
                }
                .accessibilityLabel(emoji.label)
            }
        }
    }

    // MARK: - Stickers

    private var stickerColumns: [GridItem] {
        [GridItem(.adaptive(minimum: isPanel ? 110 : 76), spacing: 8)]
    }

    private var stickerContent: some View {
        LazyVStack(alignment: .leading, spacing: 4) {
            let recents = model.recentStickers(matching: query)
            if !recents.isEmpty {
                header("Recent")
                LazyVGrid(columns: stickerColumns, spacing: 8) {
                    ForEach(recents, id: \.mediaSource.url) { image in
                        // A recent entry may be an old upload of a Billie sticker (from when Billie was orange):
                        // show and send the current one with that name instead.
                        if let billie = BillieImages.stickers.first(where: { $0.shortcode == image.shortcode }) {
                            billieStickerButton(billie)
                        } else {
                            packStickerButton(image)
                        }
                    }
                }
            }

            let billie = model.billieStickers(matching: query)
            if !billie.isEmpty {
                header("billie-stickers")
                LazyVGrid(columns: stickerColumns, spacing: 8) {
                    ForEach(billie) { image in
                        billieStickerButton(image)
                    }
                }
            }

            ForEach(model.stickerPacks(matching: query)) { pack in
                header(pack.displayName ?? L10n.commonStickers)
                LazyVGrid(columns: stickerColumns, spacing: 8) {
                    ForEach(pack.images, id: \.shortcode) { image in
                        packStickerButton(image)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 20)
    }

    private var stickerSize: CGFloat { isPanel ? 96 : 76 }

    private func billieStickerButton(_ image: BillieImage) -> some View {
        BillieHoverCell(help: image.body, cornerRadius: 12) {
            send(.billie(image))
        } label: {
            BillieLocalImage(image: image).frame(width: stickerSize, height: stickerSize).padding(6)
        }
        .accessibilityLabel(L10n.a11ySendSticker(image.body))
    }

    private func packStickerButton(_ image: ImagePack.Image) -> some View {
        BillieHoverCell(help: image.body, cornerRadius: 12) {
            send(.pack(image))
        } label: {
            LoadableImage(mediaSource: image.mediaSource, mediaProvider: mediaProvider,
                          transformer: { $0.scaledToFit() }, placeholder: { Color.clear })
                .frame(width: stickerSize, height: stickerSize)
                .padding(6)
        }
        .accessibilityLabel(L10n.a11ySendSticker(image.body))
    }

    private func send(_ choice: BillieStickerChoice) {
        onSendSticker(choice)
        close()
    }

    // MARK: - GIFs

    private var gifContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            if query.isEmpty {
                if !model.favouriteGIFs.isEmpty {
                    header("Favourites")
                    gifGrid(model.favouriteGIFs)
                }
                if !model.recentGIFs.isEmpty {
                    header("Recent")
                    gifGrid(model.recentGIFs)
                }
                header("Popular")
            }
            if model.isLoadingGIFs, model.gifResults.isEmpty {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 30)
            } else {
                gifGrid(model.gifResults)
            }
            Text("Powered by Klipy")
                .font(.compound.bodyXS)
                .foregroundStyle(.compound.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 20)
    }

    private func gifGrid(_ gifs: [BillieGIF]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(gifs) { gif in
                Button {
                    onSendGIF(gif)
                    close()
                } label: {
                    gifCell(gif)
                }
                .buttonStyle(.plain)
                .help(gif.title)
                .contextMenu {
                    Button {
                        Task { await model.toggleFavourite(gif) }
                    } label: {
                        if model.isFavourite(gif) {
                            Label("Remove from favourites", icon: \.favouriteSolid)
                        } else {
                            Label("Add to favourites", icon: \.favourite)
                        }
                    }
                }
                .accessibilityLabel(gif.title)
            }
        }
    }

    @ViewBuilder
    private func gifCell(_ gif: BillieGIF) -> some View {
        Group {
            if gif.isMatrixMedia, let url = URL(string: gif.mediaUrl), let source = try? MediaSourceProxy(url: url, mimeType: gif.mimetype) {
                LoadableImage(mediaSource: source, mediaProvider: mediaProvider,
                              transformer: { $0.scaledToFill() }, placeholder: { Color.compound.bgSubtleSecondary })
            } else {
                BillieAnimatedImage(url: gif.previewURL)
            }
        }
        .frame(height: isPanel ? 130 : 110)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
    }

    private func header(_ title: String) -> some View {
        Text(title)
            .font(.compound.bodyLGSemibold)
            .foregroundStyle(.compound.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 14)
            .padding(.bottom, 6)
            .padding(.leading, 4)
    }
}

/// A picker cell that highlights under the pointer and shows its name as a tooltip (Billie Chat's hover).
private struct BillieHoverCell<Label: View>: View {
    let help: String
    var cornerRadius: CGFloat = 8
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            label()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(isHovered ? Color.compound.bgSubtleSecondary : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(help)
    }
}

@Observable
final class BillieExpressionModel {
    private let emojiProvider: EmojiProviderProtocol?
    private let imagePackProvider: ImagePackProviderProtocol?

    private(set) var emojiCategories: [EmojiCategory] = []
    private(set) var packs: [ImagePack] = []
    private(set) var recentStickers: [ImagePack.Image] = []
    private(set) var gifResults: [BillieGIF] = []
    private(set) var favouriteGIFs: [BillieGIF] = []
    private(set) var recentGIFs: [BillieGIF] = []
    private(set) var isLoadingGIFs = false

    init(emojiProvider: EmojiProviderProtocol?, imagePackProvider: ImagePackProviderProtocol?) {
        self.emojiProvider = emojiProvider
        self.imagePackProvider = imagePackProvider
    }

    func load() async {
        if let imagePackProvider, case let .success(packs) = await imagePackProvider.imagePacks() {
            self.packs = packs
            BillieCustomEmoji.shared.update(packs: packs)
        }
        recentStickers = await BillieRecentStickers.load()
        favouriteGIFs = await BillieGIFs.favourites()
        recentGIFs = await BillieGIFs.recents()
    }

    func search(_ query: String) async {
        if !query.isEmpty {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
        }
        if let emojiProvider {
            let categories = await emojiProvider.categories(searchString: query.isEmpty ? nil : query)
            emojiCategories = categories.filter { !$0.emojis.isEmpty }
        }
        isLoadingGIFs = true
        let results = await BillieGIFs.search(query)
        guard !Task.isCancelled else { return }
        gifResults = results
        isLoadingGIFs = false
    }

    func markUsed(_ emoji: String) {
        emojiProvider?.markEmojiAsFrequentlyUsed(emoji)
    }

    func billieEmojis(matching query: String) -> [BillieImage] {
        filter(BillieImages.emojis, query)
    }

    func billieStickers(matching query: String) -> [BillieImage] {
        filter(BillieImages.stickers, query)
    }

    func recentStickers(matching query: String) -> [ImagePack.Image] {
        query.isEmpty ? recentStickers : recentStickers.filter { $0.shortcode.localizedCaseInsensitiveContains(query) }
    }

    func emoticonPacks(matching query: String) -> [ImagePack] {
        packs(where: \.isEmoticonPack, matching: query)
    }

    func stickerPacks(matching query: String) -> [ImagePack] {
        packs(where: \.isStickerPack, matching: query)
    }

    func isFavourite(_ gif: BillieGIF) -> Bool {
        favouriteGIFs.contains { $0.mediaUrl == gif.mediaUrl }
    }

    func toggleFavourite(_ gif: BillieGIF) async {
        await BillieGIFs.toggleFavourite(gif)
        favouriteGIFs = await BillieGIFs.favourites()
    }

    private func filter(_ images: [BillieImage], _ query: String) -> [BillieImage] {
        query.isEmpty ? images : images.filter { $0.shortcode.localizedCaseInsensitiveContains(query) }
    }

    private func packs(where kind: KeyPath<ImagePack, Bool>, matching query: String) -> [ImagePack] {
        packs.filter { $0[keyPath: kind] }.compactMap { pack in
            let images = query.isEmpty ? pack.images : pack.images.filter { $0.shortcode.localizedCaseInsensitiveContains(query) }
            guard !images.isEmpty else { return nil }
            return ImagePack(id: pack.id, displayName: pack.displayName, attribution: pack.attribution, avatar: pack.avatar,
                             isEmoticonPack: pack.isEmoticonPack, isStickerPack: pack.isStickerPack, images: images)
        }
    }
}
