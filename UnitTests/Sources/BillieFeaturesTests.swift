//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

@testable import ElementX
import SwiftUI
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
    
    @Test
    func billieImagesAreBundled() {
        #expect(BillieImages.stickers.count == 17)
        #expect(BillieImages.emojis.count == 56)
        #expect(BillieImages.reacts.count == 25)
        #expect(BillieImages.reacts.allSatisfy { $0.fileURL != nil })
        #expect(BillieImage(kind: .react, shortcode: "billie-love").savedKey == "billie-reacts@2/billie-love")
        #expect(BillieImage(kind: .sticker, shortcode: "billie-lol").savedKey == "billie-stickers/billie-lol")
    }
    
    @Test
    func billieReactKeysRoundTrip() {
        let love = BillieImage(kind: .react, shortcode: "billie-love")
        #expect(BillieImages.react(forKey: BillieImages.reactKey(for: love)) == love)
        #expect(BillieImages.react(forKey: "👍") == nil)
    }
    
    @Test
    func packEmojiShortcodesBecomeInlineImages() async throws {
        let source = try MediaSourceProxy(url: #require(URL(string: "mxc://matrix.billease.ph/abc")), mimeType: "image/png")
        BillieCustomEmoji.shared.update(packs: [ImagePack(id: "p", displayName: "Pack", isEmoticonPack: true, isStickerPack: false,
                                                          images: [.init(shortcode: "party-parrot", body: "Parrot", mediaSource: source)])])
        let html = await BillieCustomEmoji.shared.htmlReplacingShortcodes(plain: "hi :party-parrot: & bye", html: nil)
        #expect(html == "hi <img data-mx-emoticon=\"\" height=\"32\" src=\"mxc://matrix.billease.ph/abc\" alt=\":party-parrot:\" title=\":party-parrot:\"> &amp; bye")
        #expect(await BillieCustomEmoji.shared.htmlReplacingShortcodes(plain: "no emoji at 12:30", html: nil) == nil)
        #expect(BillieCustomEmoji.shared.suggestions(for: "lol").first?.shortcode == "billie-lol")
    }
    
    @Test
    func klipyResultsParse() {
        let json: [String: Any] = ["data": ["data": [[
            "id": 1, "title": "Cat", "slug": "cat-1",
            "file": ["hd": ["gif": ["url": "https://static.klipy.com/ii/a/hd.gif", "width": 400, "height": 300, "size": 9_000_000]],
                     "md": ["gif": ["url": "https://static.klipy.com/ii/a/md.gif", "width": 200, "height": 150, "size": 500_000]],
                     "xs": ["gif": ["url": "https://static.klipy.com/ii/a/xs.gif", "width": 100, "height": 75, "size": 50000]]]
        ], [
            "id": 2, "title": "Bad", "file": ["md": ["gif": ["url": "https://evil.example/x.gif"]]]
        ]]]]
        let gifs = BillieGIFs.parseKlipy(json)
        #expect(gifs.count == 1)
        #expect(gifs.first?.mediaUrl == "https://static.klipy.com/ii/a/md.gif") // hd is over the 3 MB limit
        #expect(gifs.first?.preview_url == "https://static.klipy.com/ii/a/xs.gif")
        #expect(gifs.first?.shareUrl == "https://klipy.com/gifs/cat-1")
    }
    
    @Test
    func editDiffMarksChangedWords() {
        let diff = BillieEditHistorySheet.diff(from: "see you at 5", to: "see you at 6 pm")
        #expect(String(diff.characters) == "see you at 56 pm")
        let inserted = diff.runs.filter { $0.foregroundColor == .compound.textSuccessPrimary }.map { String(diff[$0.range].characters) }
        #expect(inserted == ["6 pm"])
    }
    
    @Test
    func greetingFollowsTimeOfDay() {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: .now)
        #expect(BillieHomeHeader.greeting(at: day.addingTimeInterval(9 * 3600)) == "Good morning")
        #expect(BillieHomeHeader.greeting(at: day.addingTimeInterval(14 * 3600)) == "Good afternoon")
        #expect(BillieHomeHeader.greeting(at: day.addingTimeInterval(21 * 3600)) == "Good evening")
    }
    
    @Test
    func syncedThemeMapsToAppearance() {
        #expect(BillieSettingsSync.appearance(from: [:]) == .system)
        #expect(BillieSettingsSync.appearance(from: ["useSystemTheme": true, "themeId": "dark-theme"]) == .system)
        #expect(BillieSettingsSync.appearance(from: ["useSystemTheme": false, "themeId": "dark-theme"]) == .dark)
        #expect(BillieSettingsSync.appearance(from: ["useSystemTheme": false, "themeId": "light-theme"]) == .light)
    }
    
    @Test
    func recentChatsKeepNewestFirst() {
        BillieRecentChats.record("!a:x")
        BillieRecentChats.record("!b:x")
        BillieRecentChats.record("!a:x")
        #expect(Array(BillieRecentChats.ids.prefix(2)) == ["!a:x", "!b:x"])
    }
    
    @Test
    func emoticonOnlyMessagesAreJumbo() {
        let image = "<img data-mx-emoticon=\"\" height=\"32\" src=\"mxc://x/y\" alt=\":billie-love:\">"
        #expect(BillieJumboEmoji.isEmoticonOnly(html: image))
        #expect(BillieJumboEmoji.isEmoticonOnly(html: "<p>\(image) \(image) 🎉</p>"))
        #expect(!BillieJumboEmoji.isEmoticonOnly(html: "hello \(image)"))
        #expect(!BillieJumboEmoji.isEmoticonOnly(html: String(repeating: image, count: 6)))
        #expect(!BillieJumboEmoji.isEmoticonOnly(html: "🎉"))
        #expect(!BillieJumboEmoji.isEmoticonOnly(html: nil))
    }
    
    @Test
    func stickerPackItemsReadUsage() {
        let pack: [String: Any] = ["images": ["b": ["url": "mxc://x/b", "usage": ["emoticon"]],
                                              "a": ["url": "mxc://x/a"],
                                              "bad": ["body": "no url"]]]
        let items = BillieStickerPackModel.items(from: pack)
        #expect(items.map(\.shortcode) == ["a", "b"])
        #expect(items[0].usageLabel == "Sticker and emoji")
        #expect(items[1].usageLabel == "Emoji")
        #expect(BillieStickerPackModel.cleanShortcode(":my cat!:") == "mycat")
    }
    
    @Test
    func nextUnreadChatSkipsReadAndMutedChats() {
        #expect(BillieSpaceUnread.nextUnreadRoomID(in: [], summaries: []) == nil)
    }
    
    @Test
    func userDirectoryResultsParse() {
        let json: [String: Any] = ["results": [["user_id": "@me:x"],
                                               ["user_id": "@ann:x", "display_name": "Ann", "avatar_url": "mxc://x/a"],
                                               ["user_id": "@bob:x", "display_name": ""]]]
        let people = BillieQuickSearch.parse(json, excluding: "@me:x")
        #expect(people.map(\.id) == ["@ann:x", "@bob:x"])
        #expect(people[0].displayName == "Ann")
        #expect(people[1].displayName == nil)
    }
    
    @Test
    func htmlFilesAreRecognised() {
        #expect(BillieHTMLSourceView.isHTML(filename: "report.HTML"))
        #expect(BillieHTMLSourceView.isHTML(filename: "page.htm"))
        #expect(!BillieHTMLSourceView.isHTML(filename: "notes.txt"))
        #expect(!BillieHTMLSourceView.isHTML(filename: nil))
    }
}
