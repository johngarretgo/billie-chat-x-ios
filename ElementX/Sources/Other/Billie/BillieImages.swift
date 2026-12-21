//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import SwiftUI

/// A built-in Billie sticker, emoji or react, shipped with the app (`BillieStickers/`).
///
/// It is uploaded to the homeserver the first time it is sent; the `mxc://` address is kept in the
/// `com.bechat.billie_stickers.v2` account data, exactly like Billie Chat, so both apps reuse one upload.
nonisolated struct BillieImage: Hashable, Identifiable {
    enum Kind: String, Hashable {
        case sticker, emoji, react

        var folder: String {
            switch self {
            case .sticker: "billie-stickers"
            case .emoji: "billie-emojis"
            case .react: "billie-reacts"
            }
        }

        /// The account data key prefix; the reacts were redrawn once (art version 2).
        var savedKeyFolder: String {
            self == .react ? "billie-reacts@2" : folder
        }

        var pixelSize: UInt64 {
            self == .react ? 128 : 256
        }
    }

    let kind: Kind
    /// For example `billie-lol`.
    let shortcode: String

    var id: String { "\(kind.folder)/\(shortcode)" }

    /// For example "Billie lol".
    var body: String {
        "Billie " + shortcode.dropFirst("billie-".count).replacingOccurrences(of: "-", with: " ")
    }

    var fileURL: URL? {
        let fileName = kind == .react ? shortcode.replacingOccurrences(of: "-", with: "_") : shortcode
        return Bundle.main.url(forResource: fileName, withExtension: "webp", subdirectory: "BillieStickers/\(kind.folder)")
    }

    var savedKey: String { "\(kind.savedKeyFolder)/\(shortcode)" }
}

/// The catalogue of built-in Billie images and their upload cache.
enum BillieImages {
    static let savedAddressesType = "com.bechat.billie_stickers.v2"

    static let stickers = names(in: .sticker)
    static let emojis = names(in: .emoji)
    static let reacts = names(in: .react)

    /// The Billie reacts offered first in the reaction picker, as in Billie Chat.
    static let quickReacts: [BillieImage] = ["thumbsup", "love", "laugh", "wow", "cry", "party", "fire", "pray"]
        .map { BillieImage(kind: .react, shortcode: "billie-\($0)") }

    private static var uploads: [String: Task<String?, Never>] = [:]

    /// Reaction keys for Billie reacts before upload, e.g. `billie-react:billie-love`.
    static let reactKeyPrefix = "billie-react:"
    
    static func reactKey(for image: BillieImage) -> String {
        reactKeyPrefix + image.shortcode
    }
    
    static func react(forKey key: String) -> BillieImage? {
        guard key.hasPrefix(reactKeyPrefix) else { return nil }
        let shortcode = String(key.dropFirst(reactKeyPrefix.count))
        return reacts.first { $0.shortcode == shortcode }
    }
    
    /// The image with this shortcode for use inside a message, if it is a Billie emoji.
    static func emoji(shortcode: String) -> BillieImage? {
        emojis.first { $0.shortcode == shortcode }
    }

    /// The `mxc://` address to send the image with, uploading it on first use.
    static func resolve(_ image: BillieImage) async -> String? {
        let saved = await BillieAccount.shared.accountDataObject(savedAddressesType)
        if let known = saved?[image.savedKey] as? String, known.hasPrefix("mxc://") {
            return known
        }

        if let pending = uploads[image.savedKey] {
            return await pending.value
        }

        let task = Task<String?, Never> {
            guard let url = image.fileURL, let data = try? Data(contentsOf: url) else {
                MXLog.error("Missing Billie image \(image.id)")
                return nil
            }
            guard let mxc = await BillieAccount.shared.uploadMedia(mimeType: "image/webp", data: data) else {
                return nil
            }
            var latest = await BillieAccount.shared.accountDataObject(savedAddressesType) ?? [:]
            latest[image.savedKey] = mxc
            await BillieAccount.shared.setAccountData(savedAddressesType, object: latest)
            return mxc
        }
        uploads[image.savedKey] = task
        let result = await task.value
        if result == nil {
            uploads[image.savedKey] = nil
        }
        return result
    }

    /// The image as a pack image ready to send as a sticker or reaction.
    static func packImage(for image: BillieImage) async -> ImagePack.Image? {
        guard let mxc = await resolve(image),
              let url = URL(string: mxc),
              let mediaSource = try? MediaSourceProxy(url: url, mimeType: "image/webp") else {
            return nil
        }
        let size = image.fileURL.flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.size] as? UInt64 }
        let info = ImageInfo(width: image.kind.pixelSize, height: image.kind.pixelSize, mimeType: "image/webp", fileSize: size)
        return ImagePack.Image(shortcode: image.shortcode, body: image.body, mediaSource: mediaSource, info: info)
    }

    private static func names(in kind: BillieImage.Kind) -> [BillieImage] {
        let urls = Bundle.main.urls(forResourcesWithExtension: "webp", subdirectory: "BillieStickers/\(kind.folder)") ?? []
        return urls
            .map { $0.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_", with: "-") }
            .sorted()
            .map { BillieImage(kind: kind, shortcode: $0) }
    }
}
