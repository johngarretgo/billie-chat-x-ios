//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI
import SwiftUIIntrospect

/// Billie Chat X for Mac: Settings as one wide window, with a searchable menu on the left and the chosen page on the
/// right, like Billie Chat's. The pages are the usual settings screens, shown in the right-hand navigation stack.
final class BillieMacSettingsCoordinator: CoordinatorProtocol {
    private let settingsScreenCoordinator: SettingsScreenCoordinator
    private let pages: NavigationStackCoordinator
    private let firstPage: BillieMacSettings.Page
    
    /// Set before opening Settings to start on the profile page.
    static var opensProfile = false
    
    init(settingsScreenCoordinator: SettingsScreenCoordinator, pages: NavigationStackCoordinator) {
        self.settingsScreenCoordinator = settingsScreenCoordinator
        self.pages = pages
        firstPage = Self.opensProfile ? .profile : .general
        Self.opensProfile = false
        
        let context = settingsScreenCoordinator.billieContext
        pages.billieClosePane = { context.send(viewAction: .close) }
        // General is a page like the others: going back to an empty stack doesn't always redraw on the Mac, which left
        // the previous page showing.
        pages.setRootCoordinator(BilliePageCoordinator { Color.compound.bgCanvasDefault.ignoresSafeArea() }, animated: false)
        if firstPage == .profile {
            settingsScreenCoordinator.billieOpenProfile()
        } else {
            pages.push(BillieGeneralPageCoordinator(context: context), animated: false)
        }
    }
    
    func stop() {
        pages.stop()
    }
    
    func toPresentable() -> AnyView {
        AnyView(BillieMacSettings(context: settingsScreenCoordinator.billieContext, pages: pages, firstPage: firstPage))
    }
}

/// A plain view as a page of a navigation stack.
final class BilliePageCoordinator: CoordinatorProtocol {
    private let makeView: () -> AnyView
    
    init(@ViewBuilder _ makeView: @escaping () -> some View) {
        self.makeView = { AnyView(makeView()) }
    }
    
    func toPresentable() -> AnyView {
        makeView()
    }
}

final class BillieGeneralPageCoordinator: CoordinatorProtocol {
    private let context: SettingsScreenViewModel.Context
    
    init(context: SettingsScreenViewModel.Context) {
        self.context = context
    }
    
    func toPresentable() -> AnyView {
        AnyView(BillieGeneralSettings(context: context))
    }
}

struct BillieMacSettings: View {
    enum Page: Hashable {
        case profile, devices, notifications, encryption, moderation, reportProblem, crashReports
        case general, stickers, bookmarks, mediaQuality, analytics, labs, about, developerOptions, deleteAccount
    }
    
    private struct Item: Identifiable {
        let id: String
        let title: String
        let icon: KeyPath<CompoundIcons, Image>
        /// Extra words the search finds the row by.
        var keywords = ""
        /// The page a search result is on, when it's an option inside one.
        var parentTitle: String?
        var page: Page?
        var showsBadge = false
        let action: () -> Void
    }
    
    @Bindable var context: SettingsScreenViewModel.Context
    let pages: NavigationStackCoordinator
    
    @State private var selection: Page
    @State private var searchQuery = ""
    
    init(context: SettingsScreenViewModel.Context, pages: NavigationStackCoordinator, firstPage: Page) {
        self.context = context
        self.pages = pages
        _selection = State(initialValue: firstPage)
    }
    
    var body: some View {
        HStack(spacing: 0) {
            menu
                .frame(width: 290)
            Divider().ignoresSafeArea()
            pages.toPresentable()
                // Page titles the size of the menu's.
                .introspect(.navigationStack, on: .supportedVersions, scope: .receiver) { controller in
                    let font = UIFont.compoundScaled(forTextStyle: .title3)
                    let titleFont = UIFont.systemFont(ofSize: font.pointSize, weight: .semibold)
                    guard controller.navigationBar.largeTitleTextAttributes?[.font] as? UIFont != titleFont else { return }
                    controller.navigationBar.largeTitleTextAttributes = [.font: titleFont]
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.compound.bgCanvasDefault.ignoresSafeArea())
        .environment(\.compoundListIsFlat, true)
        .frame(minWidth: 700, idealWidth: 980, maxWidth: 980, minHeight: 480, idealHeight: 740, maxHeight: 740)
        .presentationSizing(.fitted)
        // A page that finishes closes itself, and General takes its place.
        .onChange(of: pages.stackCoordinators.isEmpty) { _, isEmpty in
            guard isEmpty, pages.stackCoordinators.isEmpty else { return }
            selection = .general
            showGeneral()
        }
        .sheet(isPresented: $context.isPresentingStatusPicker) {
            SettingsScreenUserStatusPickerView { action in
                context.send(viewAction: .userStatus(action))
            }
            .presentationDetents([.medium])
            .presentationBackground(.compound.bgCanvasDefault)
        }
    }
    
    // MARK: - Menu
    
    private var menu: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.commonSettings)
                .font(.compound.headingSMSemibold)
                .foregroundStyle(.compound.textPrimary)
                .padding(.horizontal, 20)
                .frame(height: 54)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    searchField
                    if searchQuery.isEmpty {
                        profileCard
                        group(L10n.commonAccountSettings, items: accountItems)
                        card { signOutRow }
                        group(L10n.commonAppSettings, items: appItems)
                        version
                    } else if results.isEmpty {
                        Text("No settings found")
                            .font(.compound.bodyMD)
                            .foregroundStyle(.compound.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 24)
                    } else {
                        group(nil, items: results)
                    }
                }
                .padding(12)
            }
        }
    }
    
    private var searchField: some View {
        HStack(spacing: 8) {
            CompoundIcon(\.search, size: .small, relativeTo: .compound.bodyMD)
                .foregroundStyle(.compound.iconSecondary)
            TextField("Search settings", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.compound.bodyMD)
                .autocorrectionDisabled()
            if !searchQuery.isEmpty {
                Button { searchQuery = "" } label: {
                    CompoundIcon(\.close, size: .xSmall, relativeTo: .compound.bodyMD)
                        .foregroundStyle(.compound.iconSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.actionClear)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.compound.bgSubtleSecondary))
    }
    
    private var profileCard: some View {
        let profile = context.viewState.userProfile
        return card {
            Button { openProfile() } label: {
                HStack(spacing: 12) {
                    LoadableAvatarImage(url: profile.avatarURL,
                                        name: profile.displayName,
                                        contentID: profile.id,
                                        avatarSize: .custom(44),
                                        mediaProvider: context.mediaProvider)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(profile.displayName ?? profile.id)
                            .font(.compound.bodyLGSemibold)
                            .foregroundStyle(.compound.textPrimary)
                        Text(profile.id)
                            .font(.compound.bodySM)
                            .foregroundStyle(.compound.textSecondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    chevron
                }
                .padding(12)
                .modifier(RowBackground(isSelected: selection == .profile))
            }
            .buttonStyle(.plain)
        }
    }
    
    private var signOutRow: some View {
        Button { context.send(viewAction: .logout) } label: {
            HStack(spacing: 12) {
                CompoundIcon(\.close, size: .small, relativeTo: .compound.bodyMD)
                Text(L10n.screenSignoutPreferenceItem).font(.compound.bodyMDSemibold)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.compound.textCriticalPrimary)
            .padding(.horizontal, 14)
            .frame(height: 46)
            .modifier(RowBackground(isSelected: false))
        }
        .buttonStyle(.plain)
    }
    
    private var version: some View {
        VStack(spacing: 2) {
            Text(L10n.settingsVersionNumber(InfoPlistReader.main.bundleShortVersionString, InfoPlistReader.main.bundleVersion))
            if let deviceID = context.viewState.deviceID {
                Text(deviceID)
            }
        }
        .font(.compound.bodyXS)
        .foregroundStyle(.compound.textSecondary)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity)
        .onTapGesture(count: 7) { context.send(viewAction: .enableDeveloperOptions) }
    }
    
    private func group(_ title: String?, items: [Item]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.compound.bodySMSemibold)
                    .foregroundStyle(.compound.textSecondary)
                    .padding(.leading, 12)
            }
            card {
                ForEach(items) { item in
                    row(item)
                    if item.id != items.last?.id {
                        Divider().padding(.leading, 44)
                    }
                }
            }
        }
    }
    
    private func card(@ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0, content: content)
            .background(Color.compound.bgSubtleSecondary)
            .clipShape(RoundedRectangle(cornerRadius: 14))
    }
    
    private func row(_ item: Item) -> some View {
        let isSelected = item.page == selection && item.parentTitle == nil
        return Button {
            if let page = item.page { open(page, item.action) } else { item.action() }
        } label: {
            HStack(spacing: 12) {
                CompoundIcon(item.icon, size: .small, relativeTo: .compound.bodyMD)
                    .foregroundStyle(isSelected ? Color.compound.iconPrimary : .compound.iconSecondary)
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.title)
                        .font(isSelected ? .compound.bodyMDSemibold : .compound.bodyMD)
                        .foregroundStyle(.compound.textPrimary)
                    if let parentTitle = item.parentTitle {
                        Text(parentTitle)
                            .font(.compound.bodyXS)
                            .foregroundStyle(.compound.textSecondary)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if item.showsBadge { BadgeView(size: 8) }
                chevron
            }
            .padding(.horizontal, 14)
            .frame(height: item.parentTitle == nil ? 46 : 54)
            .modifier(RowBackground(isSelected: isSelected))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
    
    private var chevron: some View {
        CompoundIcon(\.chevronRight, size: .small, relativeTo: .compound.bodyMD)
            .foregroundStyle(.compound.iconTertiary)
    }
    
    private struct RowBackground: ViewModifier {
        let isSelected: Bool
        @State private var isHovered = false
        
        func body(content: Content) -> some View {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(isSelected ? Color.compound.bgSubtlePrimary : isHovered ? Color.compound.bgSubtlePrimary.opacity(0.5) : .clear)
                .contentShape(Rectangle())
                .onHover { isHovered = $0 }
        }
    }
    
    // MARK: - Items
    
    /// Everything with all the typed words in it, in any order: names first, then pages before the options on them.
    private var results: [Item] {
        let words = searchQuery.split(whereSeparator: \.isWhitespace).map(String.init)
        func matches(_ text: String) -> Bool {
            words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
        let found = searchableItems.filter { matches("\($0.title) \($0.keywords) \($0.parentTitle ?? "")") }
        func rank(_ item: Item) -> Int {
            (matches(item.title) ? 0 : 2) + (item.parentTitle == nil ? 0 : 1)
        }
        return (0...3).flatMap { wanted in found.filter { rank($0) == wanted } }
    }
    
    /// The menu's rows, each followed by the options on its page.
    private var searchableItems: [Item] {
        let profile = Item(id: "profile", title: "Profile", icon: \.userProfile, keywords: "edit account name picture", page: .profile) {
            context.send(viewAction: .userDetails)
        }
        let signOut = Item(id: "signout", title: L10n.screenSignoutPreferenceItem, icon: \.signOut, keywords: "log out logout sign out") {
            context.send(viewAction: .logout)
        }
        return ([profile] + accountItems + [signOut] + appItems).flatMap { item in
            [item] + options(of: item).enumerated().map { index, option in
                Item(id: "\(item.id)-\(index)", title: option.title, icon: item.icon, keywords: option.keywords, parentTitle: item.title,
                     page: item.page, action: item.action)
            }
        }
    }
    
    private func options(of item: Item) -> [(title: String, keywords: String)] {
        switch item.id {
        case "profile":
            [(L10n.screenEditProfileDisplayName, "rename nickname"), (L10n.a11yEditAvatar, "profile picture photo image")]
        case "account":
            [("Rename a device", "session name"), ("Remove a device", "session sign out log out delete"), ("Verified devices", "verify security session")]
        case "notifications":
            [(L10n.screenNotificationSettingsEnableNotifications, "turn on off banners alerts"),
             (L10n.screenNotificationSettingsGroupChats, "rooms all messages mentions keywords"),
             (L10n.screenNotificationSettingsDirectChats, "dm people all messages mentions keywords"),
             (L10n.screenNotificationSettingsInviteForMeLabel, "invites"),
             (L10n.screenNotificationSettingsRoomMentionLabel, "everyone"),
             (L10n.screenNotificationSettingsShowAllActivityTitle, "unread dot grey chat list")]
        case "encryption":
            [(L10n.screenChatBackupKeyStorageToggleTitle, "backup"), (L10n.screenChatBackupRecoveryActionChange, "backup reset create security")]
        case "moderation":
            [(L10n.screenAdvancedSettingsSharePresence, "online offline busy status read receipts typing seen privacy"),
             (L10n.screenAdvancedSettingsHideInviteAvatarsToggleTitle, "pictures"),
             (L10n.screenAdvancedSettingsShowMediaTimelineTitle, "hide images pictures photos videos preview"),
             (L10n.commonBlockedUsers, "ignored block unblock")]
        case "general":
            [("Theme", "appearance dark light mode system"), ("Message style", "bubbles compact layout"),
             ("Text size", "font bigger smaller zoom"), ("Presence", "status online busy offline away")]
        case "stickers":
            [("My stickers", "pack rename remove"), ("My emoji", "custom emoticons pack rename remove")]
        case "media":
            [(L10n.screenAdvancedSettingsMediaCompressionTitle, "optimize compress photos videos size")]
        case "lock":
            [("Change PIN code", "passcode password"), ("Unlock with Touch ID", "biometrics fingerprint")]
        case "labs":
            [(L10n.screenLabsEnableNativeCalls, "video voice call"), (L10n.screenLabsEnableThreads, "replies"),
             (L10n.screenLabsEnableGallery, "photos images several"), (L10n.screenLabsEnableKnocking, "ask to join")]
        case "about":
            [(L10n.commonCopyright, "licence license"), (L10n.commonAcceptableUsePolicy, "terms"), (L10n.commonPrivacyPolicy, "data")]
        default:
            []
        }
    }
    
    private var accountItems: [Item] {
        let state = context.viewState
        var items = [Item]()
        items.append(Item(id: "account", title: "Manage account", icon: \.devices, keywords: "devices sessions password email", page: .devices) {
            let context = context
            push {
                BillieDevicesScreen(ownDeviceID: context.viewState.deviceID,
                                    onLinkNewDevice: context.viewState.showLinkNewDeviceButton ? { context.send(viewAction: .linkNewDevice) } : nil,
                                    onRemoveThisDevice: { context.send(viewAction: .logout) },
                                    onOpenPage: { context.send(viewAction: .manageAccount(url: $0)) })
            }
        })
        if state.showLinkNewDeviceButton {
            items.append(Item(id: "link", title: L10n.commonLinkNewDevice, icon: \.qrCode, keywords: "qr phone sign in") { context.send(viewAction: .linkNewDevice) })
        }
        for account in state.otherAccounts {
            items.append(Item(id: account.userID, title: account.userProfile.displayName ?? account.userID, icon: \.userProfile, keywords: "switch account") {
                context.send(viewAction: .switchAccount(userID: account.userID))
            })
        }
        if state.showAddAccountRow {
            items.append(Item(id: "add", title: L10n.commonAddAnotherAccount, icon: \.plus) { context.send(viewAction: .addAccount) })
        }
        items.append(Item(id: "notifications", title: L10n.screenNotificationSettingsTitle, icon: \.notifications, keywords: "sound mentions mute", page: .notifications) {
            context.send(viewAction: .notifications)
        })
        if case .secureBackup = state.securitySectionMode {
            items.append(Item(id: "encryption", title: L10n.commonEncryption, icon: \.key, keywords: "recovery key backup security",
                              page: .encryption, showsBadge: state.showSecuritySectionBadge) { context.send(viewAction: .secureBackup) })
        }
        items.append(Item(id: "moderation", title: L10n.commonModerationAndSafety, icon: \.admin, keywords: "blocked users images read receipts", page: .moderation) {
            context.send(viewAction: .moderationAndSafety)
        })
        if state.isBugReportServiceEnabled {
            items.append(Item(id: "report", title: L10n.commonReportAProblem, icon: \.chatProblem, keywords: "bug logs feedback", page: .reportProblem) {
                context.send(viewAction: .reportBug)
            })
        }
        items.append(Item(id: "crashes", title: "Crash reports", icon: \.warning, keywords: "logs", page: .crashReports) {
            push { BillieCrashReportsScreen(isEmbedded: true) }
        })
        return items
    }
    
    private var appItems: [Item] {
        let state = context.viewState
        var items = [
            Item(id: "general", title: "General", icon: \.settings, keywords: "appearance theme dark light text size message style presence status", page: .general) { showGeneral() },
            Item(id: "stickers", title: "Stickers & emoji", icon: \.sticker, page: .stickers) {
                let mediaProvider = context.mediaProvider
                push { BillieStickerPackScreen(mediaProvider: mediaProvider, isEmbedded: true) }
            },
            Item(id: "bookmarks", title: "Bookmarks", icon: \.favourite, keywords: "saved messages", page: .bookmarks) {
                push { BookmarksScreen(isEmbedded: true).navigationTitle("Bookmarks") }
            },
            Item(id: "media", title: L10n.commonMediaUploadQuality, icon: \.image, keywords: "photo video compress", page: .mediaQuality) { context.send(viewAction: .mediaUploadQuality) },
            // A pop-up, so the page on the right stays as it is.
            Item(id: "lock", title: L10n.commonScreenLock, icon: \.lock, keywords: "pin touch id") { context.send(viewAction: .appLock) }
        ]
        if state.showAnalyticsSettings {
            items.append(Item(id: "analytics", title: L10n.commonAnalytics, icon: \.chart, page: .analytics) { context.send(viewAction: .analytics) })
        }
        items.append(Item(id: "labs", title: L10n.screenAdvancedSettingsLabs, icon: \.labs, keywords: "experimental", page: .labs) { context.send(viewAction: .labs) })
        items.append(Item(id: "about", title: L10n.commonAbout, icon: \.info, keywords: "privacy terms copyright", page: .about) { context.send(viewAction: .about) })
        if state.showDeveloperOptions {
            items.append(Item(id: "developer", title: L10n.commonDeveloperOptions, icon: \.code, page: .developerOptions) { context.send(viewAction: .developerOptions) })
        }
        if state.showAccountDeactivation {
            items.append(Item(id: "delete", title: L10n.actionDeleteAccount, icon: \.delete, page: .deleteAccount) { context.send(viewAction: .deactivateAccount) })
        }
        return items
    }
    
    // MARK: - Opening pages
    
    private func open(_ page: Page, _ action: () -> Void) {
        guard page != selection else { return }
        // One at a time, as going back would: the encryption and screen lock flows follow each step.
        while !pages.stackCoordinators.isEmpty {
            pages.pop(animated: false)
        }
        selection = page
        action()
    }
    
    private func openProfile() {
        open(.profile) { context.send(viewAction: .userDetails) }
    }
    
    private func showGeneral() {
        pages.push(BillieGeneralPageCoordinator(context: context), animated: false)
    }
    
    private func push(@ViewBuilder _ view: @escaping () -> some View) {
        pages.push(BilliePageCoordinator(view))
    }
}

/// The first page: how the app looks, and how others see you.
struct BillieGeneralSettings: View {
    @Bindable var context: SettingsScreenViewModel.Context
    
    var body: some View {
        Form {
            Section {
                ListRow(label: .default(title: "Theme", icon: \.darkMode),
                        kind: .picker(selection: $context.appAppearance, items: AppAppearance.allCases.map { (title: $0.name, tag: $0) }))
                BillieAppearanceRows()
            } header: {
                Text("Appearance").compoundListSectionHeader()
            }
            
            Section {
                if context.viewState.showUserStatusInput {
                    SettingsScreenUserStatusRow(mode: context.viewState.userStatusRowMode) { action in
                        context.send(viewAction: .userStatus(action))
                    }
                }
                ListRow(label: .default(title: "Presence", icon: \.userProfile),
                        kind: .picker(selection: $context.presence, items: BilliePresence.allCases.map { (title: $0.title, tag: $0) }))
            } header: {
                Text("Your status").compoundListSectionHeader()
            }
        }
        .compoundList()
        .navigationTitle("General")
    }
}

/// The × and title of each page in the settings window; the first page of a section has no back button.
struct BillieSettingsPane: ViewModifier {
    let close: (() -> Void)?
    let isFirstPage: Bool
    
    func body(content: Content) -> some View {
        if let close {
            content
                .navigationBarBackButtonHidden(isFirstPage)
                .toolbarTitleDisplayMode(.inlineLarge)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(action: close) {
                            CompoundIcon(\.close)
                                .foregroundStyle(.compound.iconPrimary)
                        }
                        .keyboardShortcut(.cancelAction)
                        .accessibilityLabel(L10n.actionClose)
                    }
                }
        } else {
            content
        }
    }
}

extension View {
    /// An inline title: at the leading edge in the Mac's settings window, centred elsewhere.
    func billiePageTitle() -> some View {
        modifier(BilliePageTitle())
    }
}

private struct BilliePageTitle: ViewModifier {
    @Environment(\.compoundListIsFlat) private var isInSettingsWindow
    
    func body(content: Content) -> some View {
        content.toolbarTitleDisplayMode(isInSettingsWindow ? .inlineLarge : .inline)
    }
}
