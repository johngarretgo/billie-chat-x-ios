//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

@testable import ElementX
import Testing

struct BillieFeaturesTests {
    @Test
    func bookmarkIDMatchesBillieChat() {
        #expect(BookmarkStore.bookmarkID(roomID: "!abc:matrix.billease.ph", eventID: "$Xyz123-_ABCdef") == "bmk_081707f3")
        #expect(BookmarkStore.bookmarkID(roomID: "!a:b", eventID: "$1") == "bmk_7a936d41")
    }
    
    @Test
    func emoticonsBecomeEmoji() {
        #expect(Emoticons.replace(in: "thanks :)", skippingCode: nil) == "thanks 🙂")
        #expect(Emoticons.replace(in: "<3 it", skippingCode: nil) == "❤️ it")
    }
    
    @Test
    func emoticonsLeftAloneInsideWordsCodeAndLinks() {
        #expect(Emoticons.replace(in: "see (option B) :)x", skippingCode: nil) == "see (option B) :)x")
        #expect(Emoticons.replace(in: "`:)` stays", skippingCode: nil) == "`:)` stays")
        #expect(Emoticons.replace(in: "https://x.com :)", skippingCode: nil) == "https://x.com :)")
    }
}
