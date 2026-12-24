//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Combine
import Compound
import SwiftUI

/// Billie Chat's lobby: the page beside the chat list when no chat (or space) is open.
/// All Chats gets a greeting with quick actions, then Spaces, Favorites and Recents; Spaces gets your spaces.
class BillieLobbyCoordinator: CoordinatorProtocol {
    private let model: BillieLobbyModel

    init(kind: BillieLobbyModel.Kind, clientProxy: ClientProxyProtocol, mediaProvider: MediaProviderProtocol) {
        model = BillieLobbyModel(kind: kind, clientProxy: clientProxy, mediaProvider: mediaProvider)
    }

    func toPresentable() -> AnyView {
        AnyView(BillieLobbyScreen(model: model))
    }
}

/// What the lobby shows, kept up to date from the room list and the space service.
@Observable
final class BillieLobbyModel {
    enum Kind { case chats, spaces }

    struct Space: Identifiable, Equatable {
        let id: String
        let name: String
        let avatar: RoomAvatar
        let memberCount: Int
        let unreadCount: Int
    }

    struct Chat: Identifiable, Equatable {
        let id: String
        let name: String
        let avatar: RoomAvatar
        let preview: String?
        let date: Date?
        let unreadCount: UInt
        let isMention: Bool
        let isDot: Bool
    }

    static let recentCount = 8
    static let favoriteCount = 8

    let kind: Kind
    let mediaProvider: MediaProviderProtocol?
    var firstName = ""
    var spaces = [Space]()
    var favorites = [Chat]()
    var recents = [Chat]()
    /// Billie Chat X for Mac: the space picked in the rail; its lobby shows only that space's chats.
    var scopeSpaceID: String? {
        didSet { if scopeSpaceID != oldValue { recomputeChats() } }
    }
    private(set) var scopeSpaceName: String?
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()
    @ObservationIgnored private var allChats = [RoomSummary]()
    @ObservationIgnored private var descendantsBySpace = [String: Set<String>]()
    @ObservationIgnored private var spaceNames = [String: String]()

    init(kind: Kind, clientProxy: ClientProxyProtocol, mediaProvider: MediaProviderProtocol) {
        self.kind = kind
        self.mediaProvider = mediaProvider

        clientProxy.userProfilePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] profile in
                self?.firstName = Self.firstName(of: profile.displayName ?? profile.id)
            }
            .store(in: &cancellables)

        let summaries = clientProxy.staticRoomSummaryProvider.roomListPublisher
        let spaceService = clientProxy.spaceService
        spaceService.topLevelSpacesPublisher
            .combineLatest(spaceService.spaceFilterPublisher, summaries)
            .throttle(for: .seconds(1), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] topLevelSpaces, filters, summaries in
                self?.update(topLevelSpaces: topLevelSpaces, filters: filters, summaries: summaries)
            }
            .store(in: &cancellables)
    }

    /// Fixed content, for previews.
    init(kind: Kind, firstName: String, spaces: [Space], favorites: [Chat], recents: [Chat]) {
        self.kind = kind
        mediaProvider = nil
        self.firstName = firstName
        self.spaces = spaces
        self.favorites = favorites
        self.recents = recents
    }

    private func update(topLevelSpaces: [SpaceServiceRoom], filters: [SpaceServiceFilter], summaries: [RoomSummary]) {
        let descendants = Dictionary(filters.filter { $0.level == 0 }.map { ($0.room.id, $0.descendants) }) { first, _ in first }
        spaces = topLevelSpaces
            .map { space in
                Space(id: space.id,
                      name: space.name,
                      avatar: space.avatar,
                      memberCount: space.joinedMembersCount,
                      unreadCount: BillieSpaceUnread.unreadCount(in: descendants[space.id] ?? [], summaries: summaries))
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        allChats = summaries
            .filter { $0.isJoined && !$0.isSpace }
            .sorted { ($0.lastMessageDate ?? .distantPast) > ($1.lastMessageDate ?? .distantPast) }
        descendantsBySpace = Dictionary(filters.map { ($0.room.id, $0.descendants) }) { first, _ in first }
        spaceNames = Dictionary(filters.map { ($0.room.id, $0.room.name) }) { first, _ in first }
        recomputeChats()
    }
    
    private func recomputeChats() {
        var chats = allChats
        if let scopeSpaceID {
            let members = descendantsBySpace[scopeSpaceID] ?? []
            chats = chats.filter { members.contains($0.id) }
            scopeSpaceName = spaceNames[scopeSpaceID]
        } else {
            scopeSpaceName = nil
        }
        favorites = chats.filter(\.isFavourite).prefix(Self.favoriteCount).map(Self.chat)
        recents = chats.prefix(Self.recentCount).map(Self.chat)
    }

    private static func chat(_ summary: RoomSummary) -> Chat {
        let isMuted = summary.isMuted
        return Chat(id: summary.id,
                    name: summary.name,
                    avatar: summary.avatar,
                    preview: summary.lastMessage.map { String($0.characters) },
                    date: summary.lastMessageDate,
                    unreadCount: isMuted ? 0 : summary.unreadMessagesCount,
                    isMention: summary.hasUnreadMentions,
                    isDot: !isMuted && (summary.hasUnreadMessages || summary.isMarkedUnread))
    }

    static func firstName(of name: String) -> String {
        let trimmed = name.hasPrefix("@") ? String(name.dropFirst().prefix { $0 != ":" }) : name
        return String(trimmed.split(separator: " ").first ?? "")
    }
}

/// The lobby actions the flows act on: start a chat, create a space, open a space.
enum BillieLobbyAction {
    static let startChat = Notification.Name("billieLobbyStartChat")
    static let createSpace = Notification.Name("billieLobbyCreateSpace")
    static let createRoom = Notification.Name("billieLobbyCreateRoom")
    /// Shows the lobby again: closes the open chat (Chats) or space (Spaces). The tab name is the object.
    static let goToLobby = Notification.Name("billieLobbyGoToLobby")
    static let selectSpace = Notification.Name("billieLobbySelectSpace")

    static func post(_ name: Notification.Name, spaceID: String? = nil) {
        NotificationCenter.default.post(name: name, object: nil, userInfo: spaceID.map { ["spaceID": $0] })
    }

    static func spaceID(from notification: Notification) -> String? {
        notification.userInfo?["spaceID"] as? String
    }
}

struct BillieLobbyScreen: View {
    @Environment(\.billieShowsSidebarToggle) private var showsSidebarToggle
    let model: BillieLobbyModel
    var now = Date.now

    private enum Section: Hashable { case spaces, favorites, recents }

    /// Lays the page out without a scroll view, for rendering previews (ImageRenderer can't draw scroll views).
    var isStatic = false

    var body: some View {
        Group {
            if isStatic {
                content(proxy: nil)
            } else {
                ScrollViewReader { proxy in
                    ScrollView { content(proxy: proxy) }
                }
                .scrollIndicators(.hidden)
            }
        }
        .background(Color.compound.bgCanvasDefault.ignoresSafeArea())
        .onChange(of: BillieMacRail.shared.selectedSpaceID, initial: true) {
            if model.kind == .chats, ProcessInfo.processInfo.isRunningOnMac {
                model.scopeSpaceID = BillieMacRail.shared.selectedSpaceID
            }
        }
    }

    private func content(proxy: ScrollViewProxy?) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            header
            hero
            switch model.kind {
            case .chats:
                quickLinks(proxy: proxy)
                if model.scopeSpaceID == nil {
                    spacesSection.id(Section.spaces)
                }
                favoritesSection.id(Section.favorites)
                recentsSection.id(Section.recents)
            case .spaces:
                spacesSection
            }
        }
        // Billie Chat X for Mac: fills the pane like Billie Chat's lobby up to a comfortable width, then centres.
        .frame(maxWidth: Self.isMac ? 1100 : 760)
        .padding(.horizontal, Self.isMac ? 36 : 20)
        .padding(.bottom, 40)
        .frame(maxWidth: .infinity)
    }
    
    private static let isMac = ProcessInfo.processInfo.isRunningOnMac

    // MARK: - Header and hero

    private var header: some View {
        Label {
            Text(model.kind == .chats ? (model.scopeSpaceName.map { "\($0) lobby" } ?? "Lobby") : "Spaces")
                .font(.compound.bodyLGSemibold)
        } icon: {
            CompoundIcon(model.kind == .chats ? \.home : \.space, size: .small, relativeTo: .compound.bodyLG)
        }
        .foregroundStyle(.compound.textPrimary)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .leading) {
            if showsSidebarToggle, !isStatic {
                BillieSidebarToggleButton()
                    .buttonStyle(.borderless)
                    .foregroundStyle(.compound.iconPrimary)
            }
        }
        .padding(.top, 14)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(now.formatted(.dateTime.weekday(.wide).month(.wide).day()).uppercased())
                    .font(.compound.bodyXSSemibold)
                    .tracking(1)
                    .foregroundStyle(.compound.textActionAccent)
                Text(title)
                    .font(.compound.headingLGBold)
                    .foregroundStyle(.compound.textPrimary)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { actions }
                VStack(alignment: .leading, spacing: 8) { actions }
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 20)
                .fill(Color.compound.bgSubtleSecondary)
                .overlay {
                    RadialGradient(colors: [Color.compound.iconAccentPrimary.opacity(0.22), .clear],
                                   center: .topTrailing, startRadius: 0, endRadius: 320)
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                }
        }
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.compound.borderInteractiveSecondary.opacity(0.5), lineWidth: 1))
    }

    private var title: String {
        let greeting = BillieHomeHeader.greeting(at: now)
        switch model.kind {
        case .chats:
            if let spaceName = model.scopeSpaceName { return spaceName }
            return model.firstName.isEmpty ? greeting : "\(greeting), \(model.firstName)"
        case .spaces: return "Your spaces"
        }
    }

    @ViewBuilder
    private var actions: some View {
        switch model.kind {
        case .chats:
            actionButton("Start chat", icon: \.chatNew, isPrimary: true) { BillieLobbyAction.post(BillieLobbyAction.startChat) }
            actionButton("Search messages", icon: \.search) { BillieQuickSearch.searchMessages(for: "") }
        case .spaces:
            actionButton("Create space", icon: \.plus, isPrimary: true) { BillieLobbyAction.post(BillieLobbyAction.createSpace) }
        }
    }

    private func actionButton(_ title: String, icon: KeyPath<CompoundIcons, Image>, isPrimary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label {
                Text(title).font(.compound.bodyMDSemibold)
            } icon: {
                CompoundIcon(icon, size: .small, relativeTo: .compound.bodyMD)
            }
            .foregroundStyle(isPrimary ? Color.compound.textOnSolidPrimary : .compound.textPrimary)
            .padding(.horizontal, 16)
            .frame(height: 38)
            .background(Capsule().fill(isPrimary ? Color.compound.bgActionPrimaryRest : .compound.bgCanvasDefault))
            .overlay(Capsule().stroke(isPrimary ? .clear : Color.compound.borderInteractiveSecondary.opacity(0.6), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func quickLinks(proxy: ScrollViewProxy?) -> some View {
        HStack(spacing: 12) {
            if model.scopeSpaceID == nil {
                quickLink("Spaces", count: model.spaces.count, icon: \.spaceSolid) { proxy?.scrollTo(Section.spaces, anchor: .top) }
            }
            quickLink("Favorites", count: model.favorites.count, icon: \.favouriteSolid) { proxy?.scrollTo(Section.favorites, anchor: .top) }
            quickLink("Recents", count: model.recents.count, icon: \.history) { proxy?.scrollTo(Section.recents, anchor: .top) }
        }
    }

    private func quickLink(_ title: String, count: Int, icon: KeyPath<CompoundIcons, Image>, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.elementDefault) { action() }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                CompoundIcon(icon, size: .small, relativeTo: .compound.bodyMD)
                    .foregroundStyle(.compound.iconAccentPrimary)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Color.compound.iconAccentPrimary.opacity(0.14)))
                Text("\(count)")
                    .font(.compound.headingMDBold)
                    .foregroundStyle(.compound.textPrimary)
                Text(title)
                    .font(.compound.bodySM)
                    .foregroundStyle(.compound.textSecondary)
                    .lineLimit(1)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(BillieLobbyCard())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Sections

    private var spacesSection: some View {
        section("Spaces", icon: \.space, count: model.spaces.count) {
            if model.spaces.isEmpty {
                empty("You’re not in any spaces yet.")
            } else {
                grid {
                    ForEach(model.spaces) { space in
                        Button { BillieLobbyAction.post(BillieLobbyAction.selectSpace, spaceID: space.id) } label: {
                            tile(avatar: RoomAvatarImage(avatar: space.avatar, avatarSize: .custom(44), mediaProvider: model.mediaProvider),
                                 title: space.name,
                                 subtitle: "\(space.memberCount) member\(space.memberCount == 1 ? "" : "s")",
                                 badge: space.unreadCount > 0 ? AnyView(countBadge(UInt(space.unreadCount))) : nil)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var favoritesSection: some View {
        section("Favorites", icon: \.favouriteSolid, count: model.favorites.count) {
            if model.favorites.isEmpty {
                empty("Add chats here with Favourite in a chat’s menu.")
            } else {
                grid {
                    ForEach(model.favorites) { chat in
                        Button { open(chat) } label: {
                            tile(avatar: RoomAvatarImage(avatar: chat.avatar, avatarSize: .custom(44), mediaProvider: model.mediaProvider),
                                 title: chat.name,
                                 subtitle: chat.preview ?? "No messages yet",
                                 badge: unreadBadge(chat))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var recentsSection: some View {
        section("Recents", icon: \.history, count: model.recents.count) {
            if model.recents.isEmpty {
                empty("No chats yet. Start one above.")
            } else {
                VStack(spacing: 0) {
                    ForEach(model.recents) { chat in
                        Button { open(chat) } label: { recentRow(chat) }
                            .buttonStyle(.plain)
                        if chat != model.recents.last {
                            Divider().padding(.leading, 70)
                        }
                    }
                }
                .modifier(BillieLobbyCard())
            }
        }
    }

    private func section(_ title: String, icon: KeyPath<CompoundIcons, Image>, count: Int, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label {
                    Text(title).font(.compound.bodyLGSemibold)
                } icon: {
                    CompoundIcon(icon, size: .small, relativeTo: .compound.bodyLG)
                }
                .foregroundStyle(.compound.textPrimary)
                Spacer()
                Text("\(count)")
                    .font(.compound.bodySM)
                    .foregroundStyle(.compound.textSecondary)
            }
            content()
        }
    }

    private func grid(@ViewBuilder content: () -> some View) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12, content: content)
    }

    private func tile(avatar: some View, title: String, subtitle: String, badge: AnyView?) -> some View {
        HStack(spacing: 12) {
            avatar
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.compound.bodyMDSemibold)
                    .foregroundStyle(.compound.textPrimary)
                Text(subtitle)
                    .font(.compound.bodySM)
                    .foregroundStyle(.compound.textSecondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(BillieLobbyCard())
        .overlay(alignment: .topTrailing) {
            badge?.padding(10)
        }
    }

    private func recentRow(_ chat: BillieLobbyModel.Chat) -> some View {
        HStack(spacing: 12) {
            RoomAvatarImage(avatar: chat.avatar, avatarSize: .custom(44), mediaProvider: model.mediaProvider)
            VStack(alignment: .leading, spacing: 2) {
                Text(chat.name)
                    .font(.compound.bodyMDSemibold)
                    .foregroundStyle(.compound.textPrimary)
                Text(chat.preview ?? "No messages yet")
                    .font(.compound.bodySM)
                    .foregroundStyle(.compound.textSecondary)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                if let date = chat.date {
                    Text(date.formattedMinimal())
                        .font(.compound.bodyXS)
                        .foregroundStyle(.compound.textSecondary)
                }
                unreadBadge(chat)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func unreadBadge(_ chat: BillieLobbyModel.Chat) -> AnyView? {
        if chat.isMention {
            AnyView(Text("@")
                .font(.compound.bodyXSSemibold)
                .foregroundStyle(.compound.textOnSolidPrimary)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.compound.iconAccentPrimary)))
        } else if chat.unreadCount > 0 {
            AnyView(countBadge(chat.unreadCount))
        } else if chat.isDot {
            AnyView(Circle().fill(Color.compound.iconAccentPrimary).frame(width: 10, height: 10))
        } else {
            nil
        }
    }

    private func countBadge(_ count: UInt) -> some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(.compound.bodyXSSemibold)
            .foregroundStyle(.compound.textOnSolidPrimary)
            .padding(.horizontal, 6)
            .frame(minWidth: 20, minHeight: 20)
            .background(Capsule().fill(Color.compound.iconAccentPrimary))
    }

    private func empty(_ text: String) -> some View {
        Text(text)
            .font(.compound.bodySM)
            .foregroundStyle(.compound.textSecondary)
            .multilineTextAlignment(.center)
            .padding(20)
            .frame(maxWidth: .infinity)
            .modifier(BillieLobbyCard())
    }

    private func open(_ chat: BillieLobbyModel.Chat) {
        BillieRouter.open(.room(roomID: chat.id, via: []))
    }
}

private struct BillieLobbyCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 16).fill(Color.compound.bgSubtleSecondary))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.compound.borderInteractiveSecondary.opacity(0.4), lineWidth: 1))
    }
}

/// Billie Chat X for Mac: a full-width "Go to Lobby" bar at the top of the chat and space lists (user's request).
struct BillieGoToLobbyButton: View {
    let tab: BillieTab
    
    var body: some View {
        Button {
            NotificationCenter.default.post(name: BillieLobbyAction.goToLobby, object: tab == .spaces ? "spaces" : "chats")
        } label: {
            HStack(spacing: 10) {
                CompoundIcon(\.home, size: .small, relativeTo: .compound.bodyLG)
                    .foregroundStyle(.compound.iconAccentPrimary)
                Text("Go to Lobby")
                    .font(.compound.bodyLGSemibold)
                    .foregroundStyle(.compound.textPrimary)
                Spacer()
                CompoundIcon(\.chevronRight, size: .small, relativeTo: .compound.bodyLG)
                    .foregroundStyle(.compound.iconTertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.compound.bgSubtleSecondary))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }
}
