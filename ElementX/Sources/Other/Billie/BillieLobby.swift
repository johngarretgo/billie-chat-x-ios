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

    /// The lobby of one space, wherever the space is opened from (in place of Element X's space page on the Mac).
    init(spaceRoomListProxy: SpaceRoomListProxyProtocol, clientProxy: ClientProxyProtocol, mediaProvider: MediaProviderProtocol, actions: BillieSpaceLobbyActions) {
        model = BillieLobbyModel(kind: .chats, clientProxy: clientProxy, mediaProvider: mediaProvider)
        model.showSpace(spaceRoomListProxy.spaceServiceRoomPublisher.value, actions: actions)
    }
    
    func reloadRooms() {
        model.reloadRooms()
    }

    func toPresentable() -> AnyView {
        AnyView(BillieLobbyScreen(model: model))
    }
}

/// What the lobby of a space opened as its own page asks its flow to do.
struct BillieSpaceLobbyActions {
    let openRoom: (String) -> Void
    let request: (BillieSpaceSettings.Request) -> Void
    let addRoom: () -> Void
    let addSpace: () -> Void
    let left: () -> Void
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
        didSet {
            guard scopeSpaceID != oldValue else { return }
            recomputeChats()
            loadSpaceRooms()
        }
    }
    private(set) var scopeSpaceName: String?
    /// Set when the lobby is one space's own page, which then doesn't follow the rail.
    private(set) var pageSpace: SpaceServiceRoom?
    @ObservationIgnored private(set) var pageActions: BillieSpaceLobbyActions?
    /// The scoped space's own rooms and subspaces, joined or not (Billie Chat's space lobby).
    private(set) var spaceRooms = [SpaceServiceRoom]()
    /// Rooms of each joined sub-space, keyed by its ID, for its own section (as in Billie Chat).
    private(set) var subspaceRooms = [String: [SpaceServiceRoom]]()
    @ObservationIgnored private var subspaceLists = [String: SpaceRoomListProxyProtocol]()
    /// Whether you can add rooms to, or remove them from, the scoped space.
    private(set) var canEditScope = false
    @ObservationIgnored private let clientProxy: ClientProxyProtocol?
    @ObservationIgnored private var spaceRoomList: SpaceRoomListProxyProtocol?
    @ObservationIgnored private var spaceRoomsCancellables = Set<AnyCancellable>()
    @ObservationIgnored private var filtersByID = [String: SpaceServiceFilter]()
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()
    @ObservationIgnored private var allChats = [RoomSummary]()
    @ObservationIgnored private var descendantsBySpace = [String: Set<String>]()
    @ObservationIgnored private var spaceNames = [String: String]()

    init(kind: Kind, clientProxy: ClientProxyProtocol, mediaProvider: MediaProviderProtocol) {
        self.kind = kind
        self.mediaProvider = mediaProvider
        self.clientProxy = clientProxy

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
        clientProxy = nil
        self.firstName = firstName
        self.spaces = spaces
        self.favorites = favorites
        self.recents = recents
    }

    private func update(topLevelSpaces: [SpaceServiceRoom], filters: [SpaceServiceFilter], summaries: [RoomSummary]) {
        let descendants = Dictionary(filters.filter { $0.level == 0 }.map { ($0.room.id, $0.allRoomIDs(in: filters)) }) { first, _ in first }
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
        descendantsBySpace = Dictionary(filters.map { ($0.room.id, $0.allRoomIDs(in: filters)) }) { first, _ in first }
        spaceNames = Dictionary(filters.map { ($0.room.id, $0.room.name) }) { first, _ in first }
        filtersByID = Dictionary(filters.map { ($0.room.id, $0) }) { first, _ in first }
        recomputeChats()
    }
    
    // MARK: - Space rooms
    
    func showSpace(_ space: SpaceServiceRoom, actions: BillieSpaceLobbyActions) {
        pageSpace = space
        pageActions = actions
        scopeSpaceID = space.id
    }
    
    func reloadRooms() {
        Task { await spaceRoomList?.reset() }
    }
    
    /// The chat list filter for a subspace, so its arrow can scope the list to it.
    func filter(forSpaceID spaceID: String) -> SpaceServiceFilter? {
        filtersByID[spaceID]
    }
    
    func leave(_ room: SpaceServiceRoom) async -> Bool {
        guard let clientProxy, case .joined(let roomProxy) = await clientProxy.roomForIdentifier(room.id) else { return false }
        guard case .success = await roomProxy.leaveRoom() else { return false }
        await spaceRoomList?.reset()
        return true
    }
    
    func remove(_ room: SpaceServiceRoom) async -> Bool {
        guard let clientProxy, let scopeSpaceID else { return false }
        guard case .success = await clientProxy.spaceService.removeChild(room.id, from: scopeSpaceID) else { return false }
        spaceRooms.removeAll { $0.id == room.id }
        await spaceRoomList?.reset()
        return true
    }
    
    private func loadSpaceRooms() {
        spaceRoomsCancellables.removeAll()
        spaceRoomList = nil
        spaceRooms = []
        subspaceRooms = [:]
        subspaceLists = [:]
        canEditScope = false
        guard let clientProxy, let spaceID = scopeSpaceID else { return }
        Task { [weak self] in
            let spaceService = clientProxy.spaceService
            guard case .success(let list) = await spaceService.spaceRoomList(spaceID: spaceID),
                  let self, scopeSpaceID == spaceID else { return }
            spaceRoomList = list
            list.spaceRoomsPublisher
                .receive(on: DispatchQueue.main)
                .sink { [weak self] rooms in
                    self?.spaceRooms = rooms
                    self?.loadSubspaces(rooms)
                }
                .store(in: &spaceRoomsCancellables)
            // Keep paginating until the whole space is listed.
            list.paginationStatePublisher
                .receive(on: DispatchQueue.main)
                .sink { state in
                    if case .idle(endReached: false) = state { Task { await list.paginate() } }
                }
                .store(in: &spaceRoomsCancellables)
            let editable = await spaceService.editableSpaces()
            if scopeSpaceID == spaceID { canEditScope = editable.contains { $0.id == spaceID } }
        }
    }
    
    private func loadSubspaces(_ rooms: [SpaceServiceRoom]) {
        guard let clientProxy, let scope = scopeSpaceID else { return }
        for subspace in rooms where subspace.isSpace && subspace.state == .joined && subspaceLists[subspace.id] == nil {
            Task { [weak self] in
                guard case .success(let list) = await clientProxy.spaceService.spaceRoomList(spaceID: subspace.id),
                      let self, scopeSpaceID == scope, subspaceLists[subspace.id] == nil else { return }
                subspaceLists[subspace.id] = list
                list.spaceRoomsPublisher
                    .receive(on: DispatchQueue.main)
                    .sink { [weak self] rooms in self?.subspaceRooms[subspace.id] = rooms }
                    .store(in: &spaceRoomsCancellables)
                list.paginationStatePublisher
                    .receive(on: DispatchQueue.main)
                    .sink { state in
                        if case .idle(endReached: false) = state { Task { await list.paginate() } }
                    }
                    .store(in: &spaceRoomsCancellables)
            }
        }
    }
    
    /// The open space itself, for Leave Space.
    var scopeSpaceRoom: SpaceServiceRoom? {
        pageSpace ?? scopeSpaceID.flatMap { filter(forSpaceID: $0)?.room }
    }
    
    /// Every room in the open space and its sub-spaces, for Mark as Read.
    var scopeRoomIDs: Set<String> {
        guard let scopeSpaceID else { return [] }
        return descendantsBySpace[scopeSpaceID] ?? Set(spaceRooms.map(\.id))
    }
    
    private func recomputeChats() {
        var chats = allChats
        if let scopeSpaceID {
            let members = descendantsBySpace[scopeSpaceID] ?? []
            chats = chats.filter { members.contains($0.id) }
            scopeSpaceName = spaceNames[scopeSpaceID] ?? pageSpace?.name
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
    /// Create a room, or a subspace, inside the space given as `spaceID` (the space lobby's pills).
    static let addRoomToSpace = Notification.Name("billieLobbyAddRoomToSpace")
    static let addSpaceToSpace = Notification.Name("billieLobbyAddSpaceToSpace")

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
    @State private var roomsCollapsed = false
    @State private var collapsedSubspaces = Set<String>()
    @State private var isConfirmingLeaveScope = false
    @State private var pendingLeave: SpaceServiceRoom?
    @State private var pendingRemoval: SpaceServiceRoom?

    private enum Section: Hashable { case spaces, favorites, recents, rooms }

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
        // Billie Chat X for Mac: no empty bar above the page, so it starts level with the chat list's pills.
        .toolbar(Self.isMac ? .hidden : .automatic, for: .navigationBar)
        .confirmationDialog(pendingLeave.map { "Leave \($0.name)?" } ?? "",
                            isPresented: Binding(get: { pendingLeave != nil }, set: { if !$0 { pendingLeave = nil } }),
                            titleVisibility: .visible) {
            Button("Leave", role: .destructive) {
                guard let room = pendingLeave else { return }
                Task { _ = await model.leave(room) }
            }
        }
        .confirmationDialog(pendingRemoval.map { "Remove \($0.name) from \(model.scopeSpaceName ?? "this space")?" } ?? "",
                            isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }),
                            titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                guard let room = pendingRemoval else { return }
                Task { _ = await model.remove(room) }
            }
        } message: {
            Text("The room itself stays; it's only taken out of the space.")
        }
        .onChange(of: BillieMacRail.shared.selectedSpaceID, initial: true) {
            if model.kind == .chats, model.pageSpace == nil, ProcessInfo.processInfo.isRunningOnMac {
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
                if model.scopeSpaceID != nil {
                    roomsSection.id(Section.rooms)
                } else {
                    recentsSection.id(Section.recents)
                }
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
        .overlay(alignment: .trailing) {
            if Self.isMac, model.kind == .chats, let spaceID = model.scopeSpaceID {
                scopeButtons(spaceID: spaceID)
            }
        }
        .padding(.top, Self.isMac ? 12 : 14)
    }

    /// Opens a page of the space from its own flow, or through the chats when the lobby stands beside the chat list.
    private func request(_ request: BillieSpaceSettings.Request, spaceID: String) {
        if let actions = model.pageActions {
            actions.request(request)
        } else {
            BillieSpaceSettings.open(spaceID: spaceID, request: request)
        }
    }
    
    /// Billie Chat X for Mac: a space lobby's Members button and ⋯ menu (Invite, Space Settings, Leave Space), as in Billie Chat.
    private func scopeButtons(spaceID: String) -> some View {
        HStack(spacing: 6) {
            Button { request(.members, spaceID: spaceID) } label: {
                CompoundIcon(\.user, size: .medium, relativeTo: .compound.bodyLG)
                    .foregroundStyle(.compound.iconPrimary)
                    .frame(width: 36, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(BillieHoverButtonStyle())
            .help("Members")
            .accessibilityLabel("Members")
            Menu {
                Button { request(.invite, spaceID: spaceID) } label: { Label("Invite", systemImage: "person.badge.plus") }
                Button { request(.settings, spaceID: spaceID) } label: { Label("Space Settings", systemImage: "gearshape") }
                Divider()
                Button(role: .destructive) { isConfirmingLeaveScope = true } label: { Label("Leave Space", systemImage: "rectangle.portrait.and.arrow.right") }
            } label: {
                CompoundIcon(\.overflowHorizontal, size: .medium, relativeTo: .compound.bodyLG)
                    .foregroundStyle(.compound.iconPrimary)
                    .frame(width: 36, height: 32)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(BillieHoverButtonStyle())
            .fixedSize()
            .help("More options")
        }
        .confirmationDialog("Leave \(model.scopeSpaceName ?? "this space")?", isPresented: $isConfirmingLeaveScope, titleVisibility: .visible) {
            Button("Leave", role: .destructive) {
                if let room = model.scopeSpaceRoom {
                    Task { if await model.leave(room) { model.pageActions?.left() } }
                }
            }
        }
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
                    RadialGradient(colors: [Color.compound.iconInfoPrimary.opacity(0.22), .clear],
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
            if model.scopeSpaceID != nil {
                quickLink("Rooms", count: model.spaceRooms.count, icon: \.room) { proxy?.scrollTo(Section.rooms, anchor: .top) }
            } else {
                quickLink("Recents", count: model.recents.count, icon: \.history) { proxy?.scrollTo(Section.recents, anchor: .top) }
            }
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

    // MARK: - Space rooms (Billie Chat's space lobby)

    private var roomsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.elementDefault) { roomsCollapsed.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Text("Rooms").font(.compound.headingSMSemibold)
                        CompoundIcon(roomsCollapsed ? \.chevronRight : \.chevronDown, size: .small, relativeTo: .compound.bodyLG)
                    }
                    .foregroundStyle(.compound.textPrimary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer()
                if model.canEditScope, let spaceID = model.scopeSpaceID {
                    pill("Add Room", isAccent: true) {
                        if let actions = model.pageActions { actions.addRoom() } else { BillieLobbyAction.post(BillieLobbyAction.addRoomToSpace, spaceID: spaceID) }
                    }
                    pill("Add Space") {
                        if let actions = model.pageActions { actions.addSpace() } else { BillieLobbyAction.post(BillieLobbyAction.addSpaceToSpace, spaceID: spaceID) }
                    }
                }
            }
            if !roomsCollapsed {
                let rooms = Self.isMac ? model.spaceRooms.filter { !($0.isSpace && $0.state == .joined) } : model.spaceRooms
                if rooms.isEmpty {
                    empty("No rooms in this space yet.")
                } else {
                    roomCard(rooms)
                }
            }
            // Billie Chat X for Mac: each joined sub-space gets its own section with its rooms, as in Billie Chat.
            if Self.isMac {
                ForEach(model.spaceRooms.filter { $0.isSpace && $0.state == .joined }, id: \.id) { subspace in
                    subspaceSection(subspace)
                }
            }
        }
    }
    
    private func roomCard(_ rooms: [SpaceServiceRoom]) -> some View {
        VStack(spacing: 0) {
            ForEach(rooms, id: \.id) { room in
                spaceRoomRow(room)
                if room.id != rooms.last?.id {
                    Divider().padding(.leading, 70)
                }
            }
        }
        .modifier(BillieLobbyCard())
    }
    
    private func subspaceSection(_ subspace: SpaceServiceRoom) -> some View {
        let isCollapsed = collapsedSubspaces.contains(subspace.id)
        let rooms = model.subspaceRooms[subspace.id] ?? []
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.elementDefault) {
                        if isCollapsed { collapsedSubspaces.remove(subspace.id) } else { collapsedSubspaces.insert(subspace.id) }
                    }
                } label: {
                    HStack(spacing: 8) {
                        RoomAvatarImage(avatar: subspace.avatar, avatarSize: .custom(26), mediaProvider: model.mediaProvider)
                        Text(subspace.name).font(.compound.headingSMSemibold)
                        CompoundIcon(isCollapsed ? \.chevronRight : \.chevronDown, size: .small, relativeTo: .compound.bodyLG)
                    }
                    .foregroundStyle(.compound.textPrimary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer()
                Menu {
                    spaceRoomMenu(subspace, isJoined: true)
                } label: {
                    CompoundIcon(\.overflowHorizontal, size: .medium, relativeTo: .compound.bodyLG)
                        .foregroundStyle(.compound.iconSecondary)
                        .frame(width: 40, height: 32)
                        .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(BillieHoverButtonStyle())
                .fixedSize()
                .help("More options")
            }
            .padding(.top, 8)
            if !isCollapsed {
                if rooms.isEmpty {
                    empty("No rooms in \(subspace.name) yet.")
                } else {
                    roomCard(rooms)
                }
            }
        }
    }

    private func pill(_ title: String, isAccent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label {
                Text(title).font(.compound.bodyMDSemibold)
            } icon: {
                CompoundIcon(\.plus, size: .small, relativeTo: .compound.bodyMD)
            }
            .labelStyle(.custom(spacing: 6))
            .foregroundStyle(isAccent ? Color.compound.textActionAccent : .compound.textPrimary)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(Capsule().fill(isAccent ? Color.compound.iconAccentPrimary.opacity(0.14) : .compound.bgSubtleSecondary))
        }
        .buttonStyle(.plain)
    }

    private func spaceRoomRow(_ room: SpaceServiceRoom) -> some View {
        let isJoined = room.state == .joined
        return HStack(spacing: 12) {
            RoomAvatarImage(avatar: room.avatar, avatarSize: .custom(44), mediaProvider: model.mediaProvider)
            VStack(alignment: .leading, spacing: 2) {
                Text(room.name)
                    .font(.compound.bodyMDSemibold)
                    .foregroundStyle(.compound.textPrimary)
                Text(roomSubtitle(room, isJoined: isJoined))
                    .font(.compound.bodySM)
                    .foregroundStyle(.compound.textSecondary)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            Button { openSpaceRoom(room) } label: {
                CompoundIcon(\.arrowRight, size: .medium, relativeTo: .compound.bodyLG)
                    .foregroundStyle(.compound.iconSecondary)
                    .frame(width: 40, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(BillieHoverButtonStyle())
            .help(room.isSpace ? "Open space" : "Jump to room")
            Menu {
                spaceRoomMenu(room, isJoined: isJoined)
            } label: {
                CompoundIcon(\.overflowHorizontal, size: .medium, relativeTo: .compound.bodyLG)
                    .foregroundStyle(.compound.iconSecondary)
                    .frame(width: 40, height: 36)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(BillieHoverButtonStyle())
            .help("More options")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { openSpaceRoom(room) }
    }

    @ViewBuilder
    private func spaceRoomMenu(_ room: SpaceServiceRoom, isJoined: Bool) -> some View {
        if isJoined {
            if !room.isSpace {
                Button { BillieRoomInvite.open(roomID: room.id) } label: { Label("Invite", icon: \.userAdd) }
            }
            Button {
                if room.isSpace {
                    BillieSpaceSettings.open(spaceID: room.id)
                } else {
                    BillieRouter.open(.roomDetails(roomID: room.id))
                }
            } label: { Label("Settings", icon: \.settings) }
            Button(role: .destructive) { pendingLeave = room } label: { Label("Leave", icon: \.leave) }
        } else {
            Button { openSpaceRoom(room) } label: { Label("Join", icon: \.arrowRight) }
        }
        if model.canEditScope {
            Divider()
            Button(role: .destructive) { pendingRemoval = room } label: { Label("Remove", icon: \.close) }
        }
    }

    private func roomSubtitle(_ room: SpaceServiceRoom, isJoined: Bool) -> String {
        var parts = ["\(room.joinedMembersCount) member\(room.joinedMembersCount == 1 ? "" : "s")"]
        if room.isSpace { parts.insert("Space", at: 0) }
        if !isJoined { parts.append(room.state == .invited ? "Invited" : "Not joined") }
        return parts.joined(separator: " · ")
    }

    private func openSpaceRoom(_ room: SpaceServiceRoom) {
        if room.isSpace, room.state == .joined, let filter = model.filter(forSpaceID: room.id) {
            BillieTabSwitcher.select(.chats)
            BillieMacRail.shared.selectSpace?(filter)
        } else if room.state == .joined, let actions = model.pageActions {
            actions.openRoom(room.id)
        } else {
            BillieRouter.open(.room(roomID: room.id, via: room.via))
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
