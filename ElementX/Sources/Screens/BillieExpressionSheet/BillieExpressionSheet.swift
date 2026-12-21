//
// Copyright 2026 BillEase.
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

/// Billie Chat's Emoji / Sticker / GIF picker: plain text tabs with an underline and an X at the right end.
struct BillieExpressionSheet: View {
    @State private var model: BillieExpressionModel
    @State private var tab: BillieExpressionTab
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    let mediaProvider: MediaProviderProtocol?
    let onInsertText: (String) -> Void
    let onSendSticker: (BillieStickerChoice) -> Void
    let onSendGIF: (BillieGIF) -> Void

    init(tab: BillieExpressionTab,
         emojiProvider: EmojiProviderProtocol?,
         imagePackProvider: ImagePackProviderProtocol?,
         mediaProvider: MediaProviderProtocol?,
         onInsertText: @escaping (String) -> Void,
         onSendSticker: @escaping (BillieStickerChoice) -> Void,
         onSendGIF: @escaping (BillieGIF) -> Void) {
        _tab = State(initialValue: tab)
        _model = State(initialValue: BillieExpressionModel(emojiProvider: emojiProvider, imagePackProvider: imagePackProvider))
        self.mediaProvider = mediaProvider
        self.onInsertText = onInsertText
        self.onSendSticker = onSendSticker
        self.onSendGIF = onSendGIF
    }

    var body: some View {
        VStack(spacing: 0) {
            tabBar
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
        .background(Color.compound.bgCanvasDefault)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task { await model.load() }
        .task(id: query) {
            await model.search(query)
        }
        .onChange(of: tab) {
            query = ""
        }
    }

    // MARK: - Header

    private var tabBar: some View {
        HStack(spacing: 20) {
            ForEach(BillieExpressionTab.allCases) { item in
                Button {
                    tab = item
                } label: {
                    Text(item.title)
                        .font(tab == item ? .compound.bodyLGSemibold : .compound.bodyLG)
                        .foregroundStyle(tab == item ? .compound.textPrimary : .compound.textSecondary)
                        .padding(.vertical, 8)
                        .overlay(alignment: .bottom) {
                            if tab == item {
                                Rectangle()
                                    .fill(Color.compound.textActionAccent)
                                    .frame(height: 2)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Button {
                dismiss()
            } label: {
                CompoundIcon(\.close)
                    .foregroundStyle(.compound.iconSecondary)
                    .padding(6)
            }
            .accessibilityLabel(L10n.actionClose)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            CompoundIcon(\.search, size: .small, relativeTo: .compound.bodyLG)
                .foregroundStyle(.compound.iconSecondary)
            TextField(searchPrompt, text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !query.isEmpty {
                Button { query = "" } label: {
                    CompoundIcon(\.close, size: .small, relativeTo: .compound.bodyLG)
                        .foregroundStyle(.compound.iconSecondary)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.compound.bgSubtleSecondary, in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var searchPrompt: String {
        switch tab {
        case .emoji: "Search emoji"
        case .sticker: "Search stickers"
        case .gif: "Search Klipy"
        }
    }

    // MARK: - Emoji

    private var emojiContent: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 8), spacing: 6) {
            let billie = model.billieEmojis(matching: query)
            if !billie.isEmpty {
                Section { ForEach(billie) { image in
                    Button { onInsertText(":\(image.shortcode): ") } label: {
                        BillieLocalImage(image: image).frame(width: 32, height: 32)
                    }
                    .accessibilityLabel(image.body)
                } } header: { header("Billie") }
            }

            ForEach(model.emoticonPacks(matching: query)) { pack in
                Section { ForEach(pack.images, id: \.shortcode) { image in
                    Button { onInsertText(":\(image.shortcode): ") } label: {
                        LoadableImage(mediaSource: image.mediaSource, mediaProvider: mediaProvider,
                                      transformer: { $0.scaledToFit() }, placeholder: { Color.clear })
                            .frame(width: 32, height: 32)
                    }
                    .accessibilityLabel(image.body)
                } } header: { header(pack.displayName ?? L10n.a11yCustomEmoji) }
            }

            ForEach(model.emojiCategories, id: \.id) { category in
                Section { ForEach(category.emojis, id: \.id) { emoji in
                    Button {
                        model.markUsed(emoji.unicode)
                        onInsertText(emoji.unicode)
                    } label: {
                        Text(emoji.unicode).font(.system(size: 30))
                    }
                } } header: { header(ExpressionPickerEmojiCategoryViewData(id: category.id, emojis: []).name) }
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 20)
    }

    // MARK: - Stickers

    private var stickerContent: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            let recents = model.recentStickers(matching: query)
            if !recents.isEmpty {
                Section { ForEach(recents, id: \.mediaSource.url) { image in
                    packStickerButton(image)
                } } header: { header("Recent") }
            }

            let billie = model.billieStickers(matching: query)
            if !billie.isEmpty {
                Section { ForEach(billie) { image in
                    Button { send(.billie(image)) } label: {
                        BillieLocalImage(image: image).frame(width: 76, height: 76)
                    }
                    .accessibilityLabel(L10n.a11ySendSticker(image.body))
                } } header: { header("billie-stickers") }
            }

            ForEach(model.stickerPacks(matching: query)) { pack in
                Section { ForEach(pack.images, id: \.shortcode) { image in
                    packStickerButton(image)
                } } header: { header(pack.displayName ?? L10n.commonStickers) }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 20)
    }

    private func packStickerButton(_ image: ImagePack.Image) -> some View {
        Button { send(.pack(image)) } label: {
            LoadableImage(mediaSource: image.mediaSource, mediaProvider: mediaProvider,
                          transformer: { $0.scaledToFit() }, placeholder: { Color.clear })
                .frame(width: 76, height: 76)
        }
        .accessibilityLabel(L10n.a11ySendSticker(image.body))
    }

    private func send(_ choice: BillieStickerChoice) {
        onSendSticker(choice)
        dismiss()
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
        .padding(.horizontal, 12)
        .padding(.bottom, 20)
    }

    private func gifGrid(_ gifs: [BillieGIF]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
            ForEach(gifs) { gif in
                Button {
                    onSendGIF(gif)
                    dismiss()
                } label: {
                    gifCell(gif)
                }
                .buttonStyle(.plain)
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
        .frame(height: 110)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
    }

    private func header(_ title: String) -> some View {
        Text(title)
            .font(.compound.bodySMSemibold)
            .foregroundStyle(.compound.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 10)
            .padding(.leading, 4)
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
