//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct HomeScreenRoomList: View {
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    
    @ObservedObject var context: HomeScreenViewModel.Context
    
    var body: some View {
        // Hide the room list when the search bar is focused but the query is empty
        // This works hand in hand with the room list service layer filtering and
        // avoids glitches when focusing the search bar
        if !context.viewState.shouldHideRoomList {
            content
        }
    }
    
    // Billie Chat X: muted chats are folded into one section at the bottom.
    @AppStorage("billie.mutedChatsExpanded") private var isMutedExpanded = false
    // Billie Chat X: favourites in their own section on top; long-press its header to hide the section.
    @AppStorage("billie.favouritesExpanded") private var isFavouritesExpanded = true
    @AppStorage("billie.favouritesSectionHidden") private var isFavouritesSectionHidden = false
    @State private var collapsedGroups = Set<String>()
    private let activeThreads = BillieActiveThreads.shared
    
    @ViewBuilder
    private var content: some View {
        if context.viewState.bindings.filtersState.activeFilters.contains(.muted) {
            mutedFilterContent
        } else {
            sectionedContent
        }
    }
    
    /// Billie Chat X: the Muted filter: a flat list of muted chats. Alone, every muted chat (the paginated
    /// list may not have loaded them all); with other filters, a space or a search, the matching ones.
    private var mutedFilterContent: some View {
        let filtersState = context.viewState.bindings.filtersState
        let isNarrowed = filtersState.activeFilters.count > 1 || context.viewState.selectedSpaceFilter != nil || !context.viewState.bindings.searchQuery.isEmpty
        let muted = isNarrowed ? context.viewState.visibleRooms.filter(\.badges.isMuteShown) : context.viewState.mutedRooms
        return Group {
            if muted.isEmpty {
                RoomListFiltersEmptyStateView(state: filtersState)
                    .padding(.top, 40)
            } else {
                ForEach(muted) { room in
                    cell(for: room)
                }
            }
        }
    }
    
    private var sectionedContent: some View {
        let rooms = context.viewState.visibleRooms
        let showsFavouritesSection = !isFavouritesSectionHidden && context.viewState.selectedSpaceFilter == nil
        let favourites = showsFavouritesSection ? rooms.filter { $0.isFavourite && !$0.badges.isMuteShown && $0.inviter == nil } : []
        let unmuted = rooms.filter { !$0.badges.isMuteShown && !(showsFavouritesSection && $0.isFavourite && $0.inviter == nil) }
        // Unfiltered, the section lists every muted chat; with a filter, space or search it keeps to the matching ones.
        let isFiltering = context.viewState.bindings.filtersState.isFiltering || context.viewState.selectedSpaceFilter != nil || !context.viewState.bindings.searchQuery.isEmpty
        let muted = isFiltering ? rooms.filter(\.badges.isMuteShown) : context.viewState.mutedRooms
        return Group {
            if !favourites.isEmpty {
                favouritesHeader(count: favourites.count)
                if isFavouritesExpanded {
                    ForEach(favourites) { room in
                        cell(for: room)
                    }
                }
                if !unmuted.isEmpty {
                    sectionTitle("Chats")
                }
            }
            if context.viewState.billieSubspaces.isEmpty {
                ForEach(unmuted) { room in
                    cell(for: room)
                }
            } else {
                subspaceGroups(unmuted)
            }
            if !muted.isEmpty {
                mutedHeader(count: muted.count)
                if isMutedExpanded {
                    ForEach(muted) { room in
                        cell(for: room)
                    }
                }
            }
        }
    }
    
    /// Billie Chat X for Mac: a space's own chats under "Rooms", then each sub-space's chats under its name, as in Billie Chat.
    @ViewBuilder
    private func subspaceGroups(_ rooms: [HomeScreenRoom]) -> some View {
        let subspaces = context.viewState.billieSubspaces
        let grouped = subspaces.map { subspace in
            (subspace, rooms.filter { $0.roomID.map { subspace.descendants.contains($0) } ?? false })
        }
        let inSubspace = Set(grouped.flatMap { $0.1.map(\.id) })
        let direct = rooms.filter { !inSubspace.contains($0.id) }
        if !direct.isEmpty {
            groupHeader(id: "rooms", title: "Rooms")
            if !collapsedGroups.contains("rooms") {
                ForEach(direct) { room in
                    cell(for: room)
                }
            }
        }
        ForEach(grouped, id: \.0.id) { subspace, rooms in
            // Shown even without chats, unless a filter or search is hiding them.
            if !rooms.isEmpty || !(context.viewState.bindings.filtersState.isFiltering || !context.viewState.bindings.searchQuery.isEmpty) {
                groupHeader(id: subspace.room.id, title: subspace.room.name)
                if !collapsedGroups.contains(subspace.room.id) {
                    ForEach(rooms) { room in
                        cell(for: room)
                    }
                }
            }
        }
    }
    
    private func groupHeader(id: String, title: String) -> some View {
        Button {
            withAnimation(.elementDefault) {
                if collapsedGroups.contains(id) { collapsedGroups.remove(id) } else { collapsedGroups.insert(id) }
            }
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(.compound.bodyMDSemibold)
                    .lineLimit(1)
                CompoundIcon(\.chevronDown, size: .xSmall, relativeTo: .compound.bodySM)
                    .rotationEffect(.degrees(collapsedGroups.contains(id) ? -90 : 0))
                Spacer()
            }
            .foregroundStyle(.compound.textSecondary)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    
    private func favouritesHeader(count: Int) -> some View {
        Button {
            withAnimation(.elementDefault) { isFavouritesExpanded.toggle() }
        } label: {
            HStack(spacing: 6) {
                CompoundIcon(\.favouriteSolid, size: .xSmall, relativeTo: .compound.bodySMSemibold)
                    .foregroundStyle(Color(red: 0.95, green: 0.72, blue: 0.1))
                Text("Favorites (\(count))")
                    .font(.compound.bodySMSemibold)
                Spacer()
                CompoundIcon(\.chevronRight, size: .small, relativeTo: .compound.bodySM)
                    .rotationEffect(.degrees(isFavouritesExpanded ? 90 : 0))
            }
            .foregroundStyle(.compound.textSecondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                isFavouritesSectionHidden = true
            } label: {
                Label("Hide Favorites section", icon: \.visibilityOff)
            }
        }
    }
    
    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.compound.bodySMSemibold)
            .foregroundStyle(.compound.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
    }
    
    private func mutedHeader(count: Int) -> some View {
        Button {
            withAnimation(.elementDefault) { isMutedExpanded.toggle() }
        } label: {
            HStack(spacing: 6) {
                CompoundIcon(\.notificationsOff, size: .xSmall, relativeTo: .compound.bodySMSemibold)
                Text("Muted chats (\(count))")
                    .font(.compound.bodySMSemibold)
                Spacer()
                CompoundIcon(\.chevronRight, size: .small, relativeTo: .compound.bodySM)
                    .rotationEffect(.degrees(isMutedExpanded ? 90 : 0))
            }
            .foregroundStyle(.compound.textSecondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    
    @ViewBuilder
    private func cell(for room: HomeScreenRoom) -> some View {
            switch room.type {
            case .placeholder:
                HomeScreenRoomCell(room: room, isSelected: false, mediaProvider: context.mediaProvider, action: context.send)
                    .redacted(reason: .placeholder)
            case .invite:
                HomeScreenInviteCell(room: room, context: context, hideInviteAvatars: context.viewState.hideInviteAvatars)
            case .knock:
                HomeScreenKnockedCell(room: room, context: context)
            case .room:
                let isSelected = context.viewState.selectedRoomID == room.id
                
                VStack(spacing: 0) {
                    HomeScreenRoomCell(room: room,
                                       isSelected: isSelected,
                                       mediaProvider: context.mediaProvider,
                                       action: context.send)
                    if let roomID = room.roomID, let threads = activeThreads.threads[roomID], !threads.isEmpty {
                        BillieActiveThreadRows(roomID: roomID, threads: threads)
                    }
                }
                    .simultaneousGesture(TapGesture(count: 2).onEnded {
                        context.send(viewAction: .detachRoom(roomIdentifier: room.id))
                    })
                    .contextMenu {
                        if room.badges.isDotShown {
                            Button {
                                context.send(viewAction: .markRoomAsRead(roomIdentifier: room.id))
                            } label: {
                                Label(L10n.screenRoomlistMarkAsRead, icon: \.markAsRead)
                            }
                        } else {
                            Button {
                                context.send(viewAction: .markRoomAsUnread(roomIdentifier: room.id))
                            } label: {
                                Label(L10n.screenRoomlistMarkAsUnread, icon: \.markAsUnread)
                            }
                        }
                        
                        if supportsMultipleWindows {
                            Button {
                                context.send(viewAction: .detachRoom(roomIdentifier: room.id))
                            } label: {
                                Label("Open in new window", icon: \.spotlight)
                            }
                        }
                        
                        if room.isFavourite {
                            Button {
                                context.send(viewAction: .markRoomAsFavourite(roomIdentifier: room.id, isFavourite: false))
                            } label: {
                                Label(L10n.commonFavourited, icon: \.favouriteSolid)
                            }
                        } else {
                            Button {
                                context.send(viewAction: .markRoomAsFavourite(roomIdentifier: room.id, isFavourite: true))
                            } label: {
                                Label(L10n.commonFavourite, icon: \.favourite)
                            }
                        }
                        
                        BillieNotificationMenu(mode: room.notificationMode) { mode in
                            context.send(viewAction: .setNotificationMode(roomIdentifier: room.id, mode: mode))
                        }
                        
                        Button {
                            context.send(viewAction: .showRoomDetails(roomIdentifier: room.id))
                        } label: {
                            Label(L10n.commonSettings, icon: \.settings)
                        }
                        
                        if context.viewState.reportRoomEnabled {
                            Button(role: .destructive) {
                                context.send(viewAction: .reportRoom(roomIdentifier: room.id))
                            } label: {
                                Label(L10n.actionReportRoom, icon: \.chatProblem)
                            }
                        }
                        
                        Button(role: .destructive) {
                            context.send(viewAction: .leaveRoom(roomIdentifier: room.id))
                        } label: {
                            Label(L10n.actionLeaveRoom, icon: \.leave)
                        }
                    }
            }
    }
}
