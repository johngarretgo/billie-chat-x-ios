//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import SwiftUI

/// Custom emoji that can be typed as `:shortcode:`: the Billie emoji first, then the emoticons
/// from the user's and the room's image packs.
@Observable
final class BillieCustomEmoji {
    struct Entry: Hashable, Identifiable {
        enum Source: Hashable {
            case billie(BillieImage)
            case pack(MediaSourceProxy)
        }

        let shortcode: String
        let body: String
        let source: Source

        var id: String { shortcode }
    }

    static let shared = BillieCustomEmoji()

    private(set) var packEntries: [Entry] = []

    var entries: [Entry] {
        let billie = BillieImages.emojis.map { Entry(shortcode: $0.shortcode, body: $0.body, source: .billie($0)) }
        let billieCodes = Set(billie.map(\.shortcode))
        return billie + packEntries.filter { !billieCodes.contains($0.shortcode) }
    }

    /// Remembers the emoticons of the packs available in the current room.
    func update(packs: [ImagePack]) {
        var seen = Set<String>()
        packEntries = packs.filter(\.isEmoticonPack).flatMap(\.images).compactMap { image in
            guard seen.insert(image.shortcode).inserted else { return nil }
            return Entry(shortcode: image.shortcode, body: image.body, source: .pack(image.mediaSource))
        }
    }

    /// Entries whose shortcode contains the text typed after `:`, Billie emoji first.
    func suggestions(for text: String, limit: Int = 20) -> [Entry] {
        guard text.count >= 2 else { return [] }
        let lowered = text.lowercased()
        let all = entries
        let prefixed = all.filter { $0.shortcode.lowercased().hasPrefix(lowered) || $0.shortcode.lowercased().hasPrefix("billie-" + lowered) }
        let others = all.filter { $0.shortcode.lowercased().contains(lowered) && !prefixed.contains($0) }
        return Array((prefixed + others).prefix(limit))
    }

    /// Turns every known `:shortcode:` in a message into an inline custom emoji image in its HTML.
    ///
    /// Returns nil when the message has no custom emoji, so the caller keeps its own HTML.
    func htmlReplacingShortcodes(plain: String, html: String?) async -> String? {
        let source = html ?? Self.escapeHTML(plain).replacingOccurrences(of: "\n", with: "<br>")
        guard source.contains(":"), !source.contains("<code"), !source.contains("<pre") else { return nil }

        let regex = /:([A-Za-z0-9_+\-]{2,}):/
        let byCode = Dictionary(entries.map { ($0.shortcode, $0) }) { first, _ in first }
        var result = ""
        var cursor = source.startIndex
        var replaced = false
        for match in source.matches(of: regex) {
            guard let entry = byCode[String(match.output.1)], let mxc = await mxcURL(for: entry) else { continue }
            result += source[cursor..<match.range.lowerBound]
            let code = ":\(entry.shortcode):"
            result += "<img data-mx-emoticon=\"\" height=\"32\" src=\"\(mxc)\" alt=\"\(code)\" title=\"\(code)\">"
            cursor = match.range.upperBound
            replaced = true
        }
        guard replaced else { return nil }
        result += source[cursor...]
        return result
    }

    private func mxcURL(for entry: Entry) async -> String? {
        switch entry.source {
        case .billie(let image): await BillieImages.resolve(image)
        case .pack(let mediaSource): mediaSource.url.absoluteString
        }
    }

    static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

/// A custom emoji drawn from the app bundle (Billie) or the homeserver (packs).
nonisolated enum BillieJumboEmoji {
    private static let maximumCount = 5
    
    /// True when formatted HTML holds 1–5 custom emoticons and nothing else but whitespace or normal emoji.
    static func isEmoticonOnly(html: String?) -> Bool {
        guard let html else { return false }
        let imagePattern = /<img\b[^>]*data-mx-emoticon[^>]*>/
        let count = html.matches(of: imagePattern).count
        guard count > 0, count <= maximumCount else { return false }
        let remainder = html
            .replacing(imagePattern, with: "")
            .replacing(/<\/?(p|span|br)\b[^>]*>/, with: "")
            .replacingOccurrences(of: "&nbsp;", with: " ")
        let emoji = remainder.filter { !$0.isWhitespace }
        return emoji.count + count <= maximumCount && emoji.allSatisfy { $0.unicodeScalars.contains { $0.properties.isEmojiPresentation } }
    }
    
    /// Enlarges every custom emoticon in a message to the jumbo emoji size.
    static func enlarge(_ attributedString: AttributedString) {
        let font = UIFont.systemFont(ofSize: 48)
        for run in attributedString.runs {
            (run.uiKit.attachment as? EmoticonTextAttachment)?.resize(for: font)
        }
    }
}

struct BillieCustomEmojiImage: View {
    let entry: BillieCustomEmoji.Entry
    let mediaProvider: MediaProviderProtocol?
    var size: CGFloat = 32

    var body: some View {
        switch entry.source {
        case .billie(let image):
            BillieLocalImage(image: image)
                .frame(width: size, height: size)
        case .pack(let mediaSource):
            LoadableImage(mediaSource: mediaSource,
                          mediaProvider: mediaProvider,
                          transformer: { $0.scaledToFit() },
                          placeholder: { Color.clear })
                .frame(width: size, height: size)
        }
    }
}

/// A built-in Billie image from the app bundle.
struct BillieLocalImage: View {
    let image: BillieImage

    var body: some View {
        if let url = image.fileURL, let uiImage = BillieLocalImageCache.image(at: url) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFit()
        } else {
            Color.clear
        }
    }
}

enum BillieLocalImageCache {
    private static let cache = NSCache<NSURL, UIImage>()

    static func image(at url: URL) -> UIImage? {
        if let cached = cache.object(forKey: url as NSURL) { return cached }
        guard let data = try? Data(contentsOf: url), let image = UIImage(data: data) else { return nil }
        cache.setObject(image, forKey: url as NSURL)
        return image
    }
}
