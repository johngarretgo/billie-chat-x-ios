//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Compound
import Sentry
import SwiftUI

struct HomeScreen: View {
    @Environment(\.isInSidebar) private var isInSidebar
    
    @ObservedObject var context: HomeScreenViewModel.Context
    
    @State private var scrollViewAdapter = ScrollViewAdapter()
    @State private var isPresentingInbox = false
    @State private var inboxInitialTab: BillieInboxScreen.Tab = .mentions
    @AppStorage("billie.favouritesSectionHidden") private var isFavouritesSectionHidden = false
    
    @Namespace private var navigationTransitionNamespace
    private enum NavigationTransitionSourceID {
        case spaceFilters
    }
    
    var body: some View {
        HomeScreenContent(context: context, scrollViewAdapter: scrollViewAdapter)
            .alert(item: $context.alertInfo)
            .alert(item: $context.leaveRoomAlertItem,
                   actions: leaveRoomAlertActions,
                   message: leaveRoomAlertMessage)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(Compound.supportsGlass ? .inline : .automatic)
            .toolbar { toolbar }
            .toolbar(removing: .sidebarToggle) // Billie Chat X: the detail column carries the sidebar toggle.
            .toolbarRole(Compound.supportsGlass ? .editor : .automatic)
            .background(Color.compound.bgCanvasDefault.ignoresSafeArea())
            .track(screen: .Home)
            .toolbarBloom(hasSearchBar: context.viewState.isRoomListSearchEnabled)
            .sentryTrace("\(Self.self)")
            .sheet(item: $context.spaceFiltersViewModel) { vm in
                ChatsSpaceFiltersScreen(context: vm.context)
                    .navigationTransition(.zoom(sourceID: NavigationTransitionSourceID.spaceFilters,
                                                in: navigationTransitionNamespace))
            }
            .sheet(isPresented: $context.isPresentingMultiAccountAnnouncement) {
                MultiAccountAnnouncementView(context: context)
                    .onAppear { context.send(viewAction: .multiAccountAnnouncementAppeared) }
            }
            .sheet(isPresented: $isPresentingInbox) {
                BillieInboxScreen(invites: context.viewState.visibleRooms.filter { $0.inviter != nil },
                                  mediaProvider: context.mediaProvider,
                                  initialTab: inboxInitialTab) { roomID in
                    context.send(viewAction: .selectRoom(roomIdentifier: roomID))
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: BillieTabSwitcher.openInbox)) { notification in
                inboxInitialTab = (notification.userInfo?["tab"] as? String).flatMap(BillieInboxScreen.Tab.init(rawValue:)) ?? .mentions
                isPresentingInbox = true
            }
            .onChange(of: context.viewState.selectedRoomID, initial: true) {
                if ProcessInfo.processInfo.isRunningOnMac { BillieMacRail.shared.rememberSelectedRoom(context.viewState.selectedRoomID) }
            }
            .onChange(of: BillieMacRail.shared.selectedSpaceID) {
                if ProcessInfo.processInfo.isRunningOnMac { BillieMacRail.shared.restoreRoomForCurrentScope() }
            }
            .onAppear { context.send(viewAction: .screenAppeared) }
            .onChange(of: context.viewState.visibleRooms, initial: true) { updateMacRail() }
            .onChange(of: context.viewState.userProfile, initial: true) { updateMacRail() }
    }
    
    // MARK: - Private
    
    private var title: String {
        if let selectedSpace = context.viewState.selectedSpaceFilter {
            selectedSpace.room.name
        } else {
            L10n.screenRoomlistMainSpaceTitle
        }
    }
    
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // Billie Chat X: one header row, avatar and a small title, then the tab buttons (there's no tab bar).
        // It's all in the title item: on phones that dock toolbars on a vertical edge, trailing items move there.
        // On the Mac the buttons sit at the trailing edge of the chat list instead (user's request).
        if ProcessInfo.processInfo.isRunningOnMac {
            ToolbarItem(placement: Compound.supportsGlass ? .title : .principal) {
                BillieScreenHeader(title: title, tab: .chats, spaceSettingsID: BillieMacRail.shared.selectedSpaceID,
                                   avatar: EmptyView(), buttons: EmptyView()) // The rail has the avatar.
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
    
    /// Billie Chat X for Mac: the rail's unread avatars (from the whole list, not a space) and profile.
    private func updateMacRail() {
        guard ProcessInfo.processInfo.isRunningOnMac else { return }
        let rail = BillieMacRail.shared
        rail.userProfile = context.viewState.userProfile
        guard context.viewState.selectedSpaceFilter == nil, !context.viewState.bindings.filtersState.isFiltering else { return }
        rail.unreadRooms = context.viewState.visibleRooms.filter { $0.roomID != nil && $0.inviter == nil && $0.isHighlighted }
    }
    
    private var tabButtons: some View {
        BillieTabButtons(current: .chats,
                         onNew: canStartChat ? { context.send(viewAction: .startChat) } : nil)
    }
    
    private func header(buttons: some View) -> some View {
        BillieScreenHeader(title: title, tab: .chats,
                           avatar: settingsButton.buttonStyle(.borderless),
                           buttons: buttons)
            .contextMenu {
                if isFavouritesSectionHidden {
                    Button {
                        isFavouritesSectionHidden = false
                    } label: {
                        Label("Show Favorites section", icon: \.favourite)
                    }
                }
            }
    }
    
    private var canStartChat: Bool {
        switch context.viewState.roomListMode {
        case .empty, .rooms: true
        default: false
        }
    }
    
    private var settingsButton: some View {
        AvatarSettingsButton(userProfile: context.viewState.userProfile,
                             availableSessions: context.viewState.availableSessions,
                             mediaProvider: context.mediaProvider) { action in
            context.send(viewAction: .avatarAction(action))
        }
    }
    
    @ViewBuilder
    private var newRoomButton: some View {
        switch context.viewState.roomListMode {
        case .empty, .rooms:
            Button {
                context.send(viewAction: .startChat)
            } label: {
                CompoundIcon(\.plus)
            }
            .accessibilityLabel(L10n.actionStartChat)
            .accessibilityIdentifier(A11yIdentifiers.homeScreen.startChat)
        default:
            EmptyView()
        }
    }
    
    @ViewBuilder
    private func leaveRoomAlertActions(_ item: LeaveRoomAlertItem) -> some View {
        Button(item.cancelTitle, role: .cancel) { }
        Button(item.confirmationTitle, role: .destructive) {
            context.send(viewAction: .confirmLeaveRoom(roomIdentifier: item.roomID))
        }
    }
    
    private func leaveRoomAlertMessage(_ item: LeaveRoomAlertItem) -> some View {
        Text(item.subtitle)
    }
    
    private struct SpaceFiltersButton: View {
        @Environment(\.isInSidebar) private var isInSidebar
        
        var selected = false
        var action: () -> Void
        
        /// Design prefers the custom style over the system's styling of a Toggle within a toolbar,
        /// however Glass isn't supported for toolbar buttons in the sidebar on iPadOS 26 (likely due
        /// to glass on glass being discouraged by Apple), so we need to handle our styling accordingly.
        var shouldUseGlassButtonStyle: Bool {
            !isInSidebar
        }
        
        var body: some View {
            if #available(iOS 26, *), shouldUseGlassButtonStyle {
                if selected {
                    content
                        .backportButtonStyleGlassProminent()
                        .tint(.compound.bgActionPrimaryRest)
                } else {
                    content
                }
            } else {
                if selected {
                    content
                        .buttonStyle(.compound(.primary, size: .toolbarIcon))
                } else {
                    content
                        .buttonStyle(.compound(.tertiary, size: .toolbarIcon))
                }
            }
        }
        
        private var content: some View {
            Button {
                action()
            } label: {
                CompoundIcon(\.filter)
            }
            .accessibilityLabel(L10n.screenRoomlistYourSpaces)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier(A11yIdentifiers.homeScreen.spaceFilters)
        }
    }
}

// MARK: - Previews

struct HomeScreen_Previews: PreviewProvider, TestablePreview {
    static let loadingViewModel = viewModel(.skeletons)
    static let emptyViewModel = viewModel(.empty)
    static let loadedViewModel = viewModel(.rooms)
    
    static var previews: some View {
        ElementNavigationStack {
            HomeScreen(context: loadingViewModel.context)
        }
        .snapshotPreferences(expect: loadingViewModel.context.$viewState.map { state in
            state.roomListMode == .skeletons
        })
        .previewDisplayName("Loading")
        
        ElementNavigationStack {
            HomeScreen(context: emptyViewModel.context)
        }
        .snapshotPreferences(expect: emptyViewModel.context.$viewState.map { state in
            state.roomListMode == .empty
        })
        .previewDisplayName("Empty")
        
        ElementNavigationStack {
            HomeScreen(context: loadedViewModel.context)
        }
        .snapshotPreferences(expect: loadedViewModel.context.$viewState.map { state in
            state.roomListMode == .rooms
        })
        .previewDisplayName("Loaded")
    }
    
    static func viewModel(_ mode: HomeScreenRoomListMode) -> HomeScreenViewModel {
        let userID = "@alice:example.com"
        
        let roomSummaryProviderState: RoomSummaryProviderMockConfigurationState = switch mode {
        case .awaitingCachedRooms, .skeletons:
            .loading
        case .empty:
            .loaded([])
        case .rooms:
            .loaded(.mockRooms)
        }
        
        let clientProxy = ClientProxyMock(.init(userID: userID,
                                                roomSummaryProvider: RoomSummaryProviderMock(.init(state: roomSummaryProviderState))))
        
        let userSession = UserSessionMock(.init(clientProxy: clientProxy))
        
        return HomeScreenViewModel(userSession: userSession,
                                   availableSessionsPublisher: .init([.init(userSession: userSession)]),
                                   selectedRoomPublisher: CurrentValueSubject<String?, Never>(nil).asCurrentValuePublisher(),
                                   analyticsService: AnalyticsServiceMock(.init()),
                                   bugReportService: BugReportServiceMock(.init()),
                                   userIndicatorController: UserIndicatorControllerMock())
    }
}
