//
// Copyright 2025 Element Creations Ltd.
// Copyright 2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct SpacesScreen: View {
    @Bindable var context: SpacesScreenViewModel.Context
    @State private var hiddenSpaces = BillieHiddenSpaces.shared
    @State private var isShowingHiddenSpaces = false
    
    var body: some View {
        mainContent
            .navigationTitle(L10n.screenSpaceListTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .toolbar(removing: .sidebarToggle) // Billie Chat X: the detail column carries the sidebar toggle.
            .toolbarRole(Compound.supportsGlass ? .editor : .automatic)
            .background(Color.compound.bgCanvasDefault.ignoresSafeArea())
            .toolbarBloom(hasSearchBar: false)
    }
    
    @ViewBuilder
    private var mainContent: some View {
        if context.viewState.topLevelSpaces.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    if ProcessInfo.processInfo.isRunningOnMac {
                        BillieGoToLobbyButton(tab: .spaces)
                    }
                    header
                    spaces
                }
            }
        }
    }
    
    private var emptyState: some View {
        FullscreenDialog(horizontalPadding: 24) {
            TitleAndIcon(title: L10n.screenSpaceListEmptyStateTitle,
                         icon: \.spaceSolid,
                         iconStyle: .defaultSolid)
        } bottomContent: {
            Button(L10n.actionCreateSpace) {
                context.send(viewAction: .createSpace)
            }
            .buttonStyle(.compound(.primary))
        }
    }
    
    private var header: some View {
        VStack(spacing: 16) {
            BigIcon(icon: \.spaceSolid)
            
            VStack(spacing: 8) {
                Text(L10n.screenSpaceListTitle)
                    .font(.compound.headingMDBold)
                    .foregroundStyle(.compound.textPrimary)
                    .multilineTextAlignment(.center)
                
                Text(L10n.commonSpaces(context.viewState.topLevelSpaces.count))
                    .font(.compound.bodyLG)
                    .foregroundStyle(.compound.textSecondary)
                    .multilineTextAlignment(.center)
            }
            
            Text(L10n.screenSpaceListDescription)
                .font(.compound.bodyMD)
                .foregroundStyle(.compound.textPrimary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 32)
        .padding(.bottom, 24)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.compound.borderDisabled)
                .frame(height: 1 / UIScreen.main.scale)
        }
    }
    
    private var spaces: some View {
        let shown = context.viewState.topLevelSpaces.filter { !hiddenSpaces.ids.contains($0.id) }
        let hidden = context.viewState.topLevelSpaces.filter { hiddenSpaces.ids.contains($0.id) }
        return Group {
            ForEach(shown, id: \.id) { spaceServiceRoom in
                spaceCell(spaceServiceRoom, isHidden: false)
            }
            if !hidden.isEmpty {
                Button {
                    withAnimation(.elementDefault) { isShowingHiddenSpaces.toggle() }
                } label: {
                    HStack {
                        Text("Hidden spaces (\(hidden.count))")
                            .font(.compound.bodySMSemibold)
                        Spacer()
                        CompoundIcon(\.chevronRight, size: .small, relativeTo: .compound.bodySM)
                            .rotationEffect(.degrees(isShowingHiddenSpaces ? 90 : 0))
                    }
                    .foregroundStyle(.compound.textSecondary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if isShowingHiddenSpaces {
                    ForEach(hidden, id: \.id) { spaceServiceRoom in
                        spaceCell(spaceServiceRoom, isHidden: true)
                    }
                }
            }
        }
        .task { await hiddenSpaces.load() }
    }
    
    private func spaceCell(_ spaceServiceRoom: SpaceServiceRoom, isHidden: Bool) -> some View {
        let unread = context.viewState.unreadCounts[spaceServiceRoom.id] ?? 0
        return SpaceRoomCell(spaceServiceRoom: spaceServiceRoom,
                             isSelected: spaceServiceRoom.id == context.viewState.selectedSpaceID,
                             mediaProvider: context.mediaProvider) { action in
            context.send(viewAction: .spaceAction(action))
        }
        .overlay(alignment: .trailing) {
            if unread > 0 {
                Button {
                    context.send(viewAction: .openNextUnread(spaceID: spaceServiceRoom.id))
                } label: {
                    Text("\(unread)")
                        .font(.compound.bodyXSSemibold)
                        .foregroundStyle(.compound.textOnSolidPrimary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.compound.iconAccentPrimary))
                }
                .buttonStyle(.plain)
                .padding(.trailing, 44)
                .accessibilityLabel("Open next unread chat")
            }
        }
        .contextMenu {
            Button {
                context.send(viewAction: .openNextUnread(spaceID: spaceServiceRoom.id))
            } label: {
                Label("Open next unread", icon: \.markAsUnread)
            }
            Button {
                Task { await hiddenSpaces.setHidden(!isHidden, spaceID: spaceServiceRoom.id) }
            } label: {
                if isHidden {
                    Label("Show space", icon: \.visibilityOn)
                } else {
                    Label("Hide space", icon: \.visibilityOff)
                }
            }
        }
    }
    
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // Billie Chat X: the same header as Chats (there's no tab bar); + creates a space here.
        // On the Mac the buttons sit at the trailing edge of the list instead (user's request).
        if ProcessInfo.processInfo.isRunningOnMac {
            ToolbarItem(placement: Compound.supportsGlass ? .title : .principal) {
                // The rail has the avatar.
                BillieScreenHeader(title: L10n.screenSpaceListTitle, tab: .spaces, avatar: EmptyView(), buttons: EmptyView())
            }
            .backportSharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .primaryAction) {
                tabButtons
            }
            .backportSharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: Compound.supportsGlass ? .title : .principal) {
                header(buttons: tabButtons)
            }
            .backportSharedBackgroundVisibility(.hidden)
        }
    }
    
    private var tabButtons: some View {
        BillieTabButtons(current: .spaces, newLabel: L10n.actionCreateSpace) {
            context.send(viewAction: .createSpace)
        }
    }
    
    private func header(buttons: some View) -> some View {
        BillieScreenHeader(title: L10n.screenSpaceListTitle, tab: .spaces,
                           avatar: AvatarSettingsButton(userProfile: context.viewState.userProfile,
                                                        availableSessions: context.viewState.availableSessions,
                                                        mediaProvider: context.mediaProvider) { action in
                               context.send(viewAction: .avatarAction(action))
                           }
                           .buttonStyle(.borderless),
                           buttons: buttons)
    }
}

// MARK: - Previews

struct SpacesScreen_Previews: PreviewProvider, TestablePreview {
    static let viewModel = makeViewModel()
    static let emptyViewModel = makeViewModel(isEmpty: true)
    
    static var previews: some View {
        ElementNavigationStack {
            SpacesScreen(context: viewModel.context)
        }
        
        ElementNavigationStack {
            SpacesScreen(context: emptyViewModel.context)
        }
        .previewDisplayName("Empty")
    }
    
    static func makeViewModel(isEmpty: Bool = false) -> SpacesScreenViewModel {
        let clientProxy = ClientProxyMock(.init())
        clientProxy.spaceService = SpaceServiceProxyMock(.init(topLevelSpaces: isEmpty ? [] : .mockJoinedSpaces))
        
        return SpacesScreenViewModel(userSession: UserSessionMock(.init(clientProxy: clientProxy)),
                                     availableSessionsPublisher: .init([]),
                                     selectedSpacePublisher: .init(nil),
                                     userIndicatorController: UserIndicatorControllerMock())
    }
}
