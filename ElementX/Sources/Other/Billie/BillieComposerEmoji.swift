//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import SwiftUI

extension NSAttributedString.Key {
    /// The `:shortcode:` a custom emoji picture in the message bar stands for.
    static let billieCustomEmoji = NSAttributedString.Key("BillieCustomEmojiShortcode")
}

/// Billie Chat X: custom emoji shown as pictures in the plain message bar (user's request), sent as `:shortcode:`
/// so the send path turns them into custom emoji like a typed shortcode.
enum BillieComposerEmoji {
    /// The picture for an emoji, sized to the message bar's text.
    static func attributedString(shortcode: String, image: UIImage, font: UIFont) -> NSAttributedString {
        let attachment = NSTextAttachment()
        attachment.image = image
        let height = (font.lineHeight * 1.2).rounded()
        let ratio = image.size.height > 0 ? image.size.width / image.size.height : 1
        attachment.bounds = CGRect(x: 0, y: (font.capHeight - height) / 2, width: (height * ratio).rounded(), height: height)
        let string = NSMutableAttributedString(attachment: attachment)
        string.addAttributes([.font: font, .billieCustomEmoji: shortcode], range: NSRange(location: 0, length: string.length))
        return string
    }
    
    /// Replaces each emoji picture with its `:shortcode:` (only the attachment character, never text typed next to it).
    static func replacingPictures(in attributedString: NSMutableAttributedString) {
        let attachmentCharacter = Character(UnicodeScalar(NSTextAttachment.character)!)
        var location = attributedString.length - 1
        while location >= 0 {
            let range = NSRange(location: location, length: 1)
            if let shortcode = attributedString.attribute(.billieCustomEmoji, at: location, effectiveRange: nil) as? String,
               attributedString.attributedSubstring(from: range).string.first == attachmentCharacter {
                attributedString.replaceCharacters(in: range, with: ":\(shortcode):")
            }
            location -= 1
        }
    }
    
    /// The picture of an emoji: bundled for Billie emoji, downloaded for pack emoji.
    static func image(for entry: BillieCustomEmoji.Entry, mediaProvider: MediaProviderProtocol?) async -> UIImage? {
        switch entry.source {
        case .billie(let image):
            return image.fileURL.flatMap(BillieLocalImageCache.image(at:))
        case .pack(let source):
            guard let mediaProvider else { return nil }
            return try? await mediaProvider.loadImageRetryingOnReconnection(source, size: CGSize(width: 96, height: 96)).value
        }
    }
}
