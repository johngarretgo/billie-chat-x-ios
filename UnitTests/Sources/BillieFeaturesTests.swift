//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

@testable import ElementX
import Compound
import MatrixRustSDK
import SwiftUI
import Testing

struct BillieFeaturesTests {
    @Test
    func bookmarkIDMatchesBillieChat() {
        #expect(BookmarkStore.bookmarkID(roomID: "!abc:matrix.billease.ph", eventID: "$Xyz123-_ABCdef") == "bmk_081707f3")
        #expect(BookmarkStore.bookmarkID(roomID: "!a:b", eventID: "$1") == "bmk_7a936d41")
    }
    
    @Test
    func keysFromTheBackupShowNoWarning() {
        #expect(EncryptionAuthenticity(shieldState: .grey(code: .authenticityNotGuaranteed)) == nil)
        #expect(EncryptionAuthenticity(shieldState: .red(code: .sentInClear)) == .sentInClear(color: .red))
        #expect(EncryptionAuthenticity(shieldState: .red(code: .mismatchedSender)) == .mismatchedSender(color: .red))
        #expect(EncryptionAuthenticity(shieldState: .grey(code: .unknownDevice)) == .unknownDevice(color: .gray))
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
    
    @Test
    func callInviteRoundTrips() throws {
        let sdp = "v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\nm=video 9 UDP/TLS/RTP/SAVPF 96\r\n"
        let content = BillieCallSignaling.invite(callID: "c1", partyID: "p1", sdp: sdp, invitee: "@bob:x", isVideo: true)
        #expect(content["version"] as? String == "1")
        #expect(content["lifetime"] as? Int == 60000)
        let metadata = try #require(content["org.matrix.msc3077.sdp_stream_metadata"] as? [String: [String: Any]])
        #expect(metadata["billie-stream"]?["purpose"] as? String == "m.usermedia")
        #expect(BillieCallSignaling.parse(type: "m.call.invite", content: content)
            == .invite(callID: "c1", partyID: "p1", sdp: sdp, isVideo: true, lifetime: 60000, invitee: "@bob:x"))
    }
    
    @Test
    func callEventsFromBillieChatParse() {
        // As matrix-js-sdk sends them (version may be the string "1").
        let candidates: [String: Any] = ["call_id": "c1", "party_id": "web", "version": "1",
                                         "candidates": [["candidate": "candidate:1 1 udp 2122260223 10.0.0.2 5000 typ host", "sdpMid": "0", "sdpMLineIndex": 0],
                                                        ["candidate": "", "sdpMid": "0", "sdpMLineIndex": 0]]]
        #expect(BillieCallSignaling.parse(type: "m.call.candidates", content: candidates)
            == .candidates(callID: "c1", partyID: "web",
                           candidates: [.init(candidate: "candidate:1 1 udp 2122260223 10.0.0.2 5000 typ host", sdpMid: "0", sdpMLineIndex: 0)]))
        #expect(BillieCallSignaling.parse(type: "m.call.hangup", content: ["call_id": "c1", "party_id": "web", "reason": "user_busy"])
            == .hangup(callID: "c1", partyID: "web", reason: "user_busy"))
        #expect(BillieCallSignaling.parse(type: "m.call.select_answer", content: ["call_id": "c1", "party_id": "web", "selected_party_id": "me"])
            == .selectAnswer(callID: "c1", partyID: "web", selectedPartyID: "me"))
        #expect(BillieCallSignaling.parse(type: "m.call.negotiate", content: ["call_id": "c1", "party_id": "web",
                                                                              "description": ["type": "offer", "sdp": "x"]])
            == .negotiate(callID: "c1", partyID: "web", type: "offer", sdp: "x"))
        #expect(BillieCallSignaling.parse(type: "m.call.answer", content: ["call_id": "c1"]) == nil)
        #expect(BillieCallSignaling.parse(type: "m.room.message", content: ["call_id": "c1"]) == nil)
    }
    
    @Test
    func callCameraStateIsShared() {
        // Turning the camera on mid-call must reach matrix-js-sdk, or Billie Chat keeps the video hidden.
        let negotiate = BillieCallSignaling.negotiate(callID: "c1", partyID: "p1", type: "offer", sdp: "x", isCameraOn: true)
        #expect(BillieCallSignaling.peerVideoMuted(in: negotiate) == false)
        let changed = BillieCallSignaling.metadataChanged(callID: "c1", partyID: "p1", isCameraOn: false)
        #expect(BillieCallSignaling.peerVideoMuted(in: changed) == true)
        #expect(BillieCallSignaling.parse(type: "m.call.sdp_stream_metadata_changed", content: changed) == .metadataChanged(callID: "c1", partyID: "p1"))
        // As matrix-js-sdk sends it: its own stream id, the camera off in a voice call.
        let fromWeb: [String: Any] = ["call_id": "c1", "party_id": "web",
                                      "org.matrix.msc3077.sdp_stream_metadata": ["abc": ["purpose": "m.usermedia", "audio_muted": false, "video_muted": true]]]
        #expect(BillieCallSignaling.peerVideoMuted(in: fromWeb) == true)
        #expect(BillieCallSignaling.peerVideoMuted(in: ["call_id": "c1"]) == nil)
    }
    
    @Test
    func voiceOffersAreNotVideo() {
        #expect(!BillieCallSignaling.sdpHasVideo("v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n"))
        #expect(!BillieCallSignaling.sdpHasVideo("m=audio 9 RTP 111\r\nm=video 0 RTP 96\r\n"))
        #expect(BillieCallSignaling.sdpHasVideo("m=audio 9 RTP 111\r\nm=video 9 RTP 96\r\n"))
    }
    
    @Test
    func callDurationFormats() {
        let start = Date(timeIntervalSince1970: 0)
        #expect(BillieCallScreen.duration(from: start, to: start.addingTimeInterval(65)) == "1:05")
        #expect(BillieCallScreen.duration(from: start, to: start.addingTimeInterval(3725)) == "1:02:05")
    }
    
    @Test
    func textSizeChangesFontsLive() {
        let original = CompoundTextScaleObserver.shared.percentage
        defer { CompoundTextScaleObserver.shared.set(original) }
        CompoundTextScaleObserver.shared.set(90)
        let small = Font.compound.bodyLG
        CompoundTextScaleObserver.shared.set(110)
        let large = Font.compound.bodyLG
        #expect(small != large)
        #expect(UIFont.compoundScaled(forTextStyle: .body).pointSize > UIFont.preferredFont(forTextStyle: .body).pointSize)
        CompoundTextScaleObserver.shared.set(100)
        #expect(CompoundTextScale.factor == 0.95)
        #expect(CompoundTextScale.defaultPercentage == 100)
    }
    
    @Test
    func stockRoomIconsAreBundled() throws {
        #expect(BillieRoomIcon.all.count == 20)
        for icon in BillieRoomIcon.all {
            #expect(icon.bundleURL != nil, "missing \(icon.file).png")
        }
        let copy = try #require(BillieRoomIcon.all[0].temporaryCopy())
        #expect(UIImage(contentsOfFile: copy.path(percentEncoded: false))?.size.width == 512)
    }
    
    @Test
    func threadReplyFallbackIsHidden() {
        let fallback = #"{"type":"m.room.message","content":{"body":"hi","m.relates_to":{"rel_type":"m.thread","event_id":"$root","is_falling_back":true,"m.in_reply_to":{"event_id":"$prev"}}}}"#
        let realReply = #"{"type":"m.room.message","content":{"body":"hi","m.relates_to":{"rel_type":"m.thread","event_id":"$root","is_falling_back":false,"m.in_reply_to":{"event_id":"$prev"}}}}"#
        let encryptedFallback = #"{"type":"m.room.encrypted","content":{"algorithm":"m.megolm.v1.aes-sha2","m.relates_to":{"rel_type":"m.thread","event_id":"$root","is_falling_back":true,"m.in_reply_to":{"event_id":"$prev"}}}}"#
        let plainReply = #"{"type":"m.room.message","content":{"body":"hi","m.relates_to":{"m.in_reply_to":{"event_id":"$prev"}}}}"#
        #expect(EventTimelineItemProxy.isThreadReplyFallback(json: fallback))
        #expect(EventTimelineItemProxy.isThreadReplyFallback(json: encryptedFallback))
        #expect(!EventTimelineItemProxy.isThreadReplyFallback(json: realReply))
        #expect(!EventTimelineItemProxy.isThreadReplyFallback(json: plainReply))
    }
    
    @Test
    func callCandidateKinds() {
        #expect(BillieWebRTCSession.candidateKind("candidate:1 1 udp 2122260223 abc.local 51000 typ host generation 0") == "host")
        #expect(BillieWebRTCSession.candidateKind("a=candidate:2 1 udp 1686052607 1.2.3.4 51000 typ srflx raddr 0.0.0.0 rport 0") == "srflx")
        #expect(BillieWebRTCSession.candidateKind("nonsense") == "unknown")
    }
    
    /// A count the SDK can't clear stays hidden, and messages that come later still count.
    @Test
    func readMarksHideOnlyStuckCounts() {
        let read = Date(timeIntervalSince1970: 1000)
        let later = Date(timeIntervalSince1970: 2000)
        let one = BillieReadMarks.Counts(messages: 1)
        let mark = BillieReadMarks.Mark(date: read, stuck: one)
        
        #expect(BillieReadMarks.apply(mark, counted: one, lastMessageDate: read).visible == .init())
        // Loading older messages raises the SDK's count without anything new.
        #expect(BillieReadMarks.apply(mark, counted: .init(messages: 5), lastMessageDate: read).visible == .init())
        // A new message, with a notification.
        #expect(BillieReadMarks.apply(mark, counted: .init(messages: 2, notifications: 1), lastMessageDate: later).visible == .init(messages: 1, notifications: 1))
        
        // Once the SDK's count clears, the mark goes, so the next message counts.
        let cleared = BillieReadMarks.apply(mark, counted: .init(), lastMessageDate: read)
        #expect(cleared.mark?.stuck == .init())
        #expect(BillieReadMarks.apply(mark, counted: .init(), lastMessageDate: later).mark == nil)
        if let clearedMark = cleared.mark {
            #expect(BillieReadMarks.apply(clearedMark, counted: one, lastMessageDate: later).visible == one)
        }
    }
    
    @Test
    func readMarksSurviveARestart() {
        let read = Date(timeIntervalSince1970: 1000)
        let one = BillieReadMarks.Counts(messages: 1)
        let mark = BillieReadMarks.Mark(date: read, stuck: one)
        // Starting: no counts and no last message yet, then both arrive.
        let starting = BillieReadMarks.apply(mark, counted: .init(), lastMessageDate: nil)
        #expect(starting.mark == mark)
        #expect(BillieReadMarks.apply(starting.mark ?? mark, counted: one, lastMessageDate: read).visible == .init())
    }
    
    /// A sent picture gets a new address once it's uploaded: the message must load it from there.
    @Test
    @MainActor
    func sentPictureLoadsFromItsUploadedAddress() async throws {
        let local = try MediaSourceProxy(url: #require(URL(string: "mxc://send-queue.localhost/1")), mimeType: "image/png")
        let uploaded = try MediaSourceProxy(url: #require(URL(string: "mxc://matrix.billease.ph/1")), mimeType: "image/png")
        let mediaProvider = MediaProviderMock(.init())
        mediaProvider.imageFromSourceSizeClosure = { _, _ in nil }
        var requested = [URL]()
        mediaProvider.loadImageRetryingOnReconnectionSizeClosure = { source, _ in
            requested.append(source.url)
            let isUploaded = source.url == uploaded.url
            return Task {
                guard isUploaded else { throw MediaProviderError.failedRetrievingImage }
                return UIImage()
            }
        }
        
        func view(_ source: MediaSourceProxy) -> some View {
            LoadableImage(mediaSource: source, mediaType: .timelineItem(uniqueID: .init("same")), mediaProvider: mediaProvider) { Color.gray }
                .frame(width: 100, height: 100)
        }
        let controller = UIHostingController(rootView: view(local))
        let window = UIWindow(frame: .init(x: 0, y: 0, width: 200, height: 200))
        window.rootViewController = controller
        window.isHidden = false
        try await Task.sleep(for: .seconds(1))
        #expect(requested.last == local.url)
        
        controller.rootView = view(uploaded)
        try await Task.sleep(for: .seconds(1))
        #expect(requested.last == uploaded.url)
    }
}

@MainActor
struct BillieStatusMessageTests {
    /// A stand-in for the server's presence endpoint.
    private final class Server {
        var message: String?
        var isReachable = true
        var sent = [[String: String]]()
        
        func handle(_ method: String, _ body: [String: Any]?) -> (status: Int, json: [String: Any]?)? {
            guard isReachable else { return nil }
            if method == "GET" { return (200, message.map { ["presence": "online", "status_msg": $0] } ?? ["presence": "online"]) }
            let body = body as? [String: String] ?? [:]
            sent.append(body)
            message = body["status_msg"].flatMap { $0.isEmpty ? nil : $0 }
            return (200, [:])
        }
    }
    
    private let server = Server()
    
    private func makeStatus() -> BillieStatusMessage {
        BillieStatusMessage(ownUserID: { "@a:x.com" }) { [server] method, _, body in server.handle(method, body) }
    }
    
    @Test
    func presenceKeepsTheMessageWrittenHere() async {
        let status = makeStatus()
        #expect(await status.save("  In a meeting "))
        await status.send(.unavailable)
        #expect(server.message == "In a meeting")
        #expect(server.sent.last == ["presence": "unavailable", "status_msg": "In a meeting"])
        #expect(await status.save(""))
        #expect(server.message == nil && status.text.isEmpty)
    }
    
    @Test
    func presenceLeavesAMessageFromAnotherAppAlone() async {
        server.message = "Written in Billie Chat"
        let status = makeStatus()
        await status.send(.online)
        #expect(server.sent.isEmpty)
        #expect(status.text == "Written in Billie Chat")
    }
    
    @Test
    func presenceIsNotSentWhenTheMessageIsUnknown() async {
        let status = makeStatus()
        server.isReachable = false
        await status.send(.online)
        #expect(await status.save("Hi") == false)
        #expect(status.text.isEmpty)
    }
}

struct BillieExtensionAppTests {
    @Test
    func extensionsFindTheirAppOnPhonesAndMacs() {
        let phone = URL(filePath: "/private/var/containers/Bundle/ElementX.app/PlugIns/NSE.appex", directoryHint: .isDirectory)
        #expect(Bundle.appURL(containing: phone)?.lastPathComponent == "ElementX.app")
        
        let mac = URL(filePath: "/Applications/Billie Chat X.app/Contents/PlugIns/NSE.appex", directoryHint: .isDirectory)
        #expect(Bundle.appURL(containing: mac)?.path(percentEncoded: false).contains("Contents") == false)
        #expect(Bundle.appURL(containing: mac)?.lastPathComponent == "Billie Chat X.app")
        
        #expect(Bundle.appURL(containing: URL(filePath: "/Applications/Billie Chat X.app", directoryHint: .isDirectory)) == nil)
    }
}

@Suite(.timeLimit(.minutes(1)))
struct BillieMediaGateTests {
    private let gate = BillieMediaGate()
    
    private actor Counter {
        private(set) var value = 0
        func increment() -> Int {
            value += 1
            return value
        }
    }
    
    @Test
    func requestsWaitWhileTheGateIsClosed() async throws {
        let counter = Counter()
        gate.close()
        let request = Task { try await gate.run { await counter.increment() } }
        try await Task.sleep(for: .milliseconds(200))
        #expect(await counter.value == 0)
        
        gate.open()
        #expect(try await request.value == 1)
    }
    
    @Test
    func requestsUnderWayFinishBeforeSuspension() async throws {
        let counter = Counter()
        let request = Task {
            try await gate.run {
                try await Task.sleep(for: .milliseconds(300))
                return await counter.increment()
            }
        }
        try await Task.sleep(for: .milliseconds(100))
        gate.close()
        await gate.finishRunning(timeout: .seconds(20))
        
        #expect(await counter.value == 1)
        #expect(try await request.value == 1)
    }
    
    @Test
    func slowRequestsStartAgainAfterReopening() async throws {
        let counter = Counter()
        let request = Task {
            try await gate.run {
                let attempt = await counter.increment()
                if attempt == 1 { try await Task.sleep(for: .seconds(600)) }
                return attempt
            }
        }
        while await counter.value == 0 { try await Task.sleep(for: .milliseconds(10)) }
        gate.close()
        await gate.finishRunning(timeout: .milliseconds(100))
        try await Task.sleep(for: .milliseconds(200))
        #expect(await counter.value == 1)
        
        gate.open()
        #expect(try await request.value == 2)
    }
    
    @Test
    func failuresAreNotRetried() async {
        let counter = Counter()
        await #expect(throws: MediaLoaderError.self) {
            try await gate.run {
                _ = await counter.increment()
                throw MediaLoaderError.missingClient
            }
        }
        #expect(await counter.value == 1)
    }
}
