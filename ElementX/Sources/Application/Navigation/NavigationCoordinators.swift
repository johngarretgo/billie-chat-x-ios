//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Compound
import SwiftUI

/// Class responsible for displaying 2 coordinators side by side and collapsing them
/// into a single navigation stack on compact layouts
@Observable class NavigationSplitCoordinator: CoordinatorProtocol, CustomStringConvertible {
    fileprivate let placeholderModule: NavigationModule
    
    fileprivate var sidebarModule: NavigationModule? {
        didSet {
            if let oldValue {
                logPresentationChange("Remove sidebar", oldValue)
                oldValue.tearDown()
            }
            
            if let sidebarModule {
                logPresentationChange("Set sidebar", sidebarModule)
                sidebarModule.coordinator?.start()
            }
        }
    }
    
    /// The currently displayed sidebar coordinator
    var sidebarCoordinator: (any CoordinatorProtocol)? {
        sidebarModule?.coordinator
    }
    
    fileprivate var detailModule: NavigationModule? {
        didSet {
            billieDismissKeyboard()
            if let oldValue {
                logPresentationChange("Remove detail", oldValue)
                oldValue.tearDown()
            }
            
            if let detailModule {
                logPresentationChange("Set detail", detailModule)
                detailModule.coordinator?.start()
            }
        }
    }
    
    /// The currently displayed detail coordinator
    var detailCoordinator: (any CoordinatorProtocol)? {
        detailModule?.coordinator
    }
    
    fileprivate var sheetModule: NavigationModule? {
        didSet {
            if let oldValue {
                logPresentationChange("Remove sheet", oldValue)
                oldValue.tearDown()
            }
            
            if let sheetModule {
                logPresentationChange("Set sheet", sheetModule)
                sheetModule.coordinator?.start()
            }
        }
    }
    
    /// The currently displayed sheet coordinator
    var sheetCoordinator: (any CoordinatorProtocol)? {
        sheetModule?.coordinator
    }
    
    fileprivate var fullScreenCoverModule: NavigationModule? {
        didSet {
            if let oldValue {
                logPresentationChange("Remove fullscreen cover", oldValue)
                oldValue.tearDown()
            }
            
            if let fullScreenCoverModule {
                logPresentationChange("Set fullscreen cover", fullScreenCoverModule)
                fullScreenCoverModule.coordinator?.start()
            }
        }
    }
    
    /// The currently displayed fullscreen cover coordinator
    var fullScreenCoverCoordinator: (any CoordinatorProtocol)? {
        fullScreenCoverModule?.coordinator
    }
    
    fileprivate var compactLayoutRootModule: NavigationModule? {
        if let sidebarNavigationStackCoordinator = sidebarModule?.coordinator as? NavigationStackCoordinator {
            if let sidebarRootModule = sidebarNavigationStackCoordinator.rootModule {
                return sidebarRootModule
            }
        } else if let sidebarModule {
            return sidebarModule
        }
        return nil
    }
    
    var compactLayoutRootCoordinator: (any CoordinatorProtocol)? {
        compactLayoutRootModule?.coordinator
    }
    
    var compactLayoutStackModules: [NavigationModule] {
        get {
            getCompactStackModules()
        }
        set {
            setCompactStackModules(newValue)
        }
    }
    
    private func getCompactStackModules() -> [NavigationModule] {
        // Start building the new compact layout navigation stack
        var stackModules: [NavigationModule] = []
        // If the sidebar is a stackCoordinator then use it's root as the compact layout root
        // and push its children to the compact layout stack
        if let sidebarNavigationStackCoordinator = sidebarModule?.coordinator as? NavigationStackCoordinator {
            stackModules.append(contentsOf: sidebarNavigationStackCoordinator.stackModules)
        }
        
        // If the detail is a stackCoordinator then push its root and children to the compact layout stack
        if let detailNavigationStackCoordinator = detailModule?.coordinator as? NavigationStackCoordinator {
            if let detailRootCoordinator = detailNavigationStackCoordinator.rootModule {
                stackModules.append(detailRootCoordinator)
            }
            
            stackModules.append(contentsOf: detailNavigationStackCoordinator.stackModules)
        } else if let detailModule { // Otherwise just push it entirely
            stackModules.append(detailModule)
        }
        return stackModules
    }
    
    private func setCompactStackModules(_ modules: [NavigationModule]) {
        guard compactLayoutStackModules != modules else { return }
        
        let diffs = modules.difference(from: compactLayoutStackModules)
        diffs.forEach { change in
            switch change {
            case .insert:
                break
            case .remove(_, let module, _):
                processCompactLayoutStackModuleRemoval(module)
            }
        }
    }
    
    var compactLayoutStackCoordinators: [any CoordinatorProtocol] {
        compactLayoutStackModules.compactMap(\.coordinator)
    }
    
    /// Tracks the current column visibility of the split view. Only meaningful in regular (non-compact) layouts.
    var columnVisibility = NavigationSplitViewVisibility.all
    
    /// Default NavigationSplitCoordinator initialiser
    /// - Parameter placeholderCoordinator: coordinator to use if no siderbar or detail is set
    init(placeholderCoordinator: CoordinatorProtocol) {
        placeholderModule = NavigationModule(placeholderCoordinator)
    }
    
    /// Set the coordinator to be used on the split's left pannel
    /// - Parameters:
    ///   - coordinator: the sidebar coordinator
    ///   - animated: whether the transition should be animated
    ///   - dismissalCallback: called when this particular sidebar coordinator has removed/replaced
    func setSidebarCoordinator(_ coordinator: (any CoordinatorProtocol)?, animated: Bool = true, dismissalCallback: (() -> Void)? = nil) {
        guard let coordinator else {
            sidebarModule = nil
            return
        }
        
        if sidebarModule?.coordinator === coordinator {
            fatalError("Cannot use the same coordinator more than once")
        }
        
        var transaction = Transaction()
        transaction.disablesAnimations = !animated
        
        withTransaction(transaction) {
            sidebarModule = NavigationModule(coordinator, dismissalCallback: dismissalCallback)
        }
    }
    
    /// Set the coordinator to be used on the split's right pannel
    /// - Parameters:
    ///   - coordinator: the detail coordinator
    ///   - animated: whether the transition should be animated
    ///   - dismissalCallback: called when this particular detail coordinator has removed/replaced
    func setDetailCoordinator(_ coordinator: (any CoordinatorProtocol)?, animated: Bool = true, dismissalCallback: (() -> Void)? = nil) {
        guard let coordinator else {
            detailModule = nil
            return
        }
        
        if detailModule?.coordinator === coordinator {
            fatalError("Cannot use the same coordinator more than once")
        }
        
        var transaction = Transaction()
        transaction.disablesAnimations = !animated
        
        withTransaction(transaction) {
            detailModule = NavigationModule(coordinator, dismissalCallback: dismissalCallback)
        }
    }
    
    /// Present a sheet on top of the split view
    /// - Parameters:
    ///   - coordinator: the coordinator to display
    ///   - animated: whether the transition should be animated
    ///   - dismissalCallback: called when the sheet has been dismissed, programatically or otherwise
    func setSheetCoordinator(_ coordinator: (any CoordinatorProtocol)?, animated: Bool = true, dismissalCallback: (() -> Void)? = nil) {
        guard let coordinator else {
            sheetModule = nil
            return
        }
        
        if sheetModule?.coordinator === coordinator {
            fatalError("Cannot use the same coordinator more than once")
        }
        
        var transaction = Transaction()
        transaction.disablesAnimations = !animated
        
        withTransaction(transaction) {
            sheetModule = NavigationModule(coordinator, dismissalCallback: dismissalCallback)
        }
    }
    
    /// Present a fullscreen cover on top of the split view
    /// - Parameters:
    ///   - coordinator: the coordinator to display
    ///   - animated: whether the transition should be animated
    ///   - dismissalCallback: called when the fullscreen cover has been dismissed, programatically or otherwise
    func setFullScreenCoverCoordinator(_ coordinator: (any CoordinatorProtocol)?, animated: Bool = true, dismissalCallback: (() -> Void)? = nil) {
        guard let coordinator else {
            fullScreenCoverModule = nil
            return
        }
        
        if fullScreenCoverModule?.coordinator === coordinator {
            fatalError("Cannot use the same coordinator more than once")
        }
        
        var transaction = Transaction()
        transaction.disablesAnimations = !animated
        
        withTransaction(transaction) {
            fullScreenCoverModule = NavigationModule(coordinator, dismissalCallback: dismissalCallback)
        }
    }
    
    // MARK: - CoordinatorProtocol
    
    func toPresentable() -> AnyView {
        AnyView(NavigationSplitCoordinatorView(navigationSplitCoordinator: self))
    }
    
    func stop() {
        releaseAllCoordinatorReferences()
    }
    
    // MARK: - CustomStringConvertible
    
    var description: String {
        switch (sidebarModule?.coordinator, detailModule?.coordinator) {
        case (.some(let sidebarCoordinator), .some(let detailCoordinator)):
            return "NavigationSplitCoordinator(\(sidebarCoordinator) | \(detailCoordinator))"
        case (.some(let sidebarCoordinator), .none):
            return "NavigationSplitCoordinator(\(sidebarCoordinator) | Empty)"
        case (.none, .some(let detailCoordinator)):
            return "NavigationSplitCoordinator(Empty | \(detailCoordinator))"
        case (.none, .none):
            return "NavigationSplitCoordinator(Empty | Empty)"
        }
    }
    
    // MARK: - Private
    
    /// The NavigationStack has a tendency to hold on to path items for longer than needed. We work around that by manually nilling the coordinator
    /// when a NavigationModule is dismissed. As the NavigationModule is just a wrapper multiple instances of it continuing living is of no consequence
    /// https://stackoverflow.com/questions/73885353/found-a-strange-behaviour-of-state-when-combined-to-the-new-navigation-stack/
    ///
    /// For added complexity, the NavigationSplitCoordinator has an internal compact layout NavigationStack for which we need to manually nil things again
    private func releaseAllCoordinatorReferences() {
        sidebarModule?.tearDown()
        detailModule?.tearDown()
        sheetModule?.tearDown()
        fullScreenCoverModule?.tearDown()
        
        compactLayoutRootModule?.tearDown()
        compactLayoutStackModules.forEach { module in
            module.tearDown()
        }
    }
    
    private func logPresentationChange(_ change: String, _ module: NavigationModule) {
        if let coordinator = module.coordinator {
            MXLog.info("\(self) \(change): \(coordinator)")
        }
    }
    
    /// Manually process changes to the compact layout navigation stack and update embedded components
    /// We need to either: pop from the detail, nil the detail or pop from the sidebar
    private func processCompactLayoutStackModuleRemoval(_ module: NavigationModule) {
        if let sidebarNavigationStackCoordinator = sidebarModule?.coordinator as? NavigationStackCoordinator,
           sidebarNavigationStackCoordinator.stackModules.contains(module) {
            sidebarNavigationStackCoordinator.stackModules.removeAll { $0 == module }
        }
        
        if module == detailModule {
            detailModule = nil
        }
        
        if let detailNavigationStackCoordinator = detailModule?.coordinator as? NavigationStackCoordinator {
            if detailNavigationStackCoordinator.stackModules.contains(module) {
                detailNavigationStackCoordinator.stackModules.removeAll { $0 == module }
            } else if module == detailNavigationStackCoordinator.rootModule {
                detailModule = nil
            }
        }
    }
}

extension EnvironmentValues {
    /// Whether or not the current view is part of the sidebar module of a `NavigationSplitCoordinator`.
    @Entry var isInSidebar = false
    /// Billie Chat X: whether the view is the detail column of a side-by-side split, which shows the sidebar toggle.
    @Entry var billieShowsSidebarToggle = false
}

/// Billie Chat X: whether the chat list beside a chat is hidden (landscape split), shared by both tabs.
@Observable
final class BillieSidebar {
    static let shared = BillieSidebar()
    var isHidden = false
}

/// The button that hides the chat list, at the leading edge of the detail column's header.
/// While the list is hidden the system shows its own button in that spot, so this one steps aside.
/// Billie Chat X: hides or shows the chat list beside the detail column.
struct BillieSidebarToggleButton: View {
    var body: some View {
        Button { BillieSidebar.shared.isHidden.toggle() } label: {
            CompoundIcon(\.sidebar)
        }
        .accessibilityLabel(BillieSidebar.shared.isHidden ? "Show chat list" : "Hide chat list")
    }
}

/// Billie Chat X: turns off the split view's own sidebar button (`displayModeButtonVisibility`), which
/// `.toolbar(removing: .sidebarToggle)` doesn't always remove; `BillieSidebarToggleButton` replaces it.
private struct BillieHideSystemSidebarButton: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) { controller.hideButton() }
    
    final class Controller: UIViewController {
        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            hideButton()
        }
        
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            hideButton()
        }
        
        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            hideButton()
        }
        
        func hideButton() {
            hideButtonInWindow()
            // SwiftUI may reconfigure a split view after this update (tab switch, rotation); check again after it.
            DispatchQueue.main.async { [weak self] in self?.hideButtonInWindow() }
        }
        
        /// Every split view in the window: each tab has its own, and one can be rebuilt on rotation.
        private func hideButtonInWindow() {
            guard let root = view.window?.rootViewController ?? parent else { return }
            var pending = [root]
            while let controller = pending.popLast() {
                if let splitViewController = controller as? UISplitViewController,
                   splitViewController.displayModeButtonVisibility != .never {
                    splitViewController.displayModeButtonVisibility = .never
                }
                pending.append(contentsOf: controller.children)
                if let presented = controller.presentedViewController { pending.append(presented) }
            }
        }
    }
}

private struct NavigationSplitCoordinatorView: View {
    @Environment(\.tabViewHorizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    
    @Bindable var navigationSplitCoordinator: NavigationSplitCoordinator
    /// Billie Chat X: when this tab's split view last appeared; nil while another tab is showing.
    @State private var sidebarShownAt: Date?
    
    var body: some View {
        Group {
            if horizontalSizeClass == .compact {
                navigationStack
            } else {
                navigationSplitView
            }
        }
        // This needs to be handled on the top level otherwise sheets
        // will be automatically dismissed on hierarchy changes.
        // Embedded NavigationStackCoordinators will present their sheets
        // through the NavigationSplitCoordinator as well.
        .sheet(item: $navigationSplitCoordinator.sheetModule) { module in
            module.coordinator?.toPresentable()
                .id(module.id)
        }
        .fullScreenCover(item: $navigationSplitCoordinator.fullScreenCoverModule) { module in
            module.coordinator?.toPresentable()
                .id(module.id)
        }
        .onChange(of: navigationSplitCoordinator.columnVisibility) { oldValue, _ in
            // Preserve the current column visibility when backgrounding the app
            if scenePhase == .background {
                navigationSplitCoordinator.columnVisibility = oldValue
            }
        }
        .ignoresSafeArea(edges: Compound.supportsGlass ? [] : .all) // When embedded in a TabView on iPadOS 18 there's a gap at the top.
    }
    
    /// The NavigationStack that will be used in compact layouts
    var navigationStack: some View {
        // swiftlint:disable:next prefer_element_navigation_stack
        NavigationStack(path: $navigationSplitCoordinator.compactLayoutStackModules) {
            navigationSplitCoordinator.compactLayoutRootModule?.coordinator?.toPresentable()
                .id(navigationSplitCoordinator.compactLayoutRootModule?.id) // Is a nil ID ok?
                .navigationDestination(for: NavigationModule.self) { module in
                    module.coordinator?.toPresentable()
                        .id(module.id)
                }
        }
    }
    
    private func applySidebarHidden(animated: Bool) {
        guard scenePhase == .active else { return }
        let isHidden = BillieSidebar.shared.isHidden && !ProcessInfo.processInfo.isRunningOnMac // No toggle on the Mac.
        let visibility: NavigationSplitViewVisibility = isHidden ? .detailOnly : .all
        guard navigationSplitCoordinator.columnVisibility != visibility else { return }
        if animated {
            withAnimation(.elementDefault) { navigationSplitCoordinator.columnVisibility = visibility }
        } else {
            navigationSplitCoordinator.columnVisibility = visibility
        }
    }
    
    /// The NavigationSplitView that will be used in non-compact layouts
    var navigationSplitView: some View {
        NavigationSplitView(columnVisibility: $navigationSplitCoordinator.columnVisibility) {
            Group {
                if let sidebarModule = navigationSplitCoordinator.sidebarModule {
                    sidebarModule.coordinator?.toPresentable()
                        .id(sidebarModule.id)
                } else {
                    navigationSplitCoordinator.placeholderModule.coordinator?.toPresentable()
                        .id(navigationSplitCoordinator.placeholderModule.id)
                }
            }
            .environment(\.isInSidebar, true)
            .toolbar(removing: .sidebarToggle)
            // Billie Chat X for Mac: wide enough to show every filter pill, through Muted (user's request).
            .billieMacChatListWidth()
            // The tab rail's background tracks the detail module, so exclude the sidebar's background value.
            .transformPreference(CompoundBackgroundPreferenceKey.self) { $0 = nil }
            .overlay(alignment: .trailing) { NavigationSidebarDivider() }
        } detail: {
            Group {
                if let detailModule = navigationSplitCoordinator.detailModule {
                    detailModule.coordinator?.toPresentable()
                        .id(detailModule.id)
                } else {
                    navigationSplitCoordinator.placeholderModule.coordinator?.toPresentable()
                        .id(navigationSplitCoordinator.placeholderModule.id)
                }
            }
            .environment(\.billieShowsSidebarToggle, !ProcessInfo.processInfo.isRunningOnMac) // The Mac always shows the list.
            .toolbar(removing: .sidebarToggle) // Ours shows in both states.
        }
        // Billie Chat X: synced only while active. In the background the app switcher snapshot changes the
        // visibility, the restore above puts it back, and syncing then ping-pongs past the 10 s watchdog.
        .onAppear {
            sidebarShownAt = .now
            applySidebarHidden(animated: false)
            // The system may still settle a newly shown tab's columns; put the shared state back after it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { applySidebarHidden(animated: false) }
        }
        .onDisappear { sidebarShownAt = nil }
        .onChange(of: scenePhase) { applySidebarHidden(animated: false) }
        .onChange(of: BillieSidebar.shared.isHidden) { applySidebarHidden(animated: true) }
        // Swipes and the system can still change the visibility directly.
        // Only a settled, visible tab speaks for both: a tab being shown or hidden (e.g. switching to
        // Spaces) has its columns changed by the system, which hid the other tab's list too.
        .onChange(of: navigationSplitCoordinator.columnVisibility) { _, visibility in
            guard scenePhase == .active,
                  let sidebarShownAt, Date.now.timeIntervalSince(sidebarShownAt) > 0.6 else { return }
            let isHidden = visibility == .detailOnly
            if BillieSidebar.shared.isHidden != isHidden { BillieSidebar.shared.isHidden = isHidden }
        }
        .background { BillieHideSystemSidebarButton() }
        .navigationSplitViewStyle(.balanced)
        .navigationDestination(for: NavigationModule.self) { module in
            module.coordinator?.toPresentable()
                .id(module.id)
        }
        .animation(.elementDefault, value: navigationSplitCoordinator.sidebarModule)
        .animation(.noAnimation, value: navigationSplitCoordinator.detailModule) // Don't crossfade the detail transition on iPad.
    }
}

/// The vertical divider that separates the sidebar from its neighbours on iOS 27, where the sidebar is no longer inset.
struct NavigationSidebarDivider: View {
    var body: some View {
        if #available(iOS 27, *) {
            HStack(spacing: 0) { // The stack is necessary for the divider's orientation.
                Divider()
            }
            .ignoresSafeArea()
        }
    }
}

// MARK: - NavigationStackCoordinator

/// Class responsible for displaying a normal "NavigationController" style hierarchy
@Observable class NavigationStackCoordinator: CoordinatorProtocol, CustomStringConvertible {
    private(set) weak var navigationSplitCoordinator: NavigationSplitCoordinator?
    
    fileprivate var rootModule: NavigationModule? {
        didSet {
            billieDismissKeyboard()
            if let oldValue {
                logPresentationChange("Remove root", oldValue)
                oldValue.tearDown()
            }
            
            if let rootModule {
                logPresentationChange("Set root", rootModule)
                rootModule.coordinator?.start()
            }
        }
    }
    
    /// The stack's current root coordinator
    var rootCoordinator: (any CoordinatorProtocol)? {
        rootModule?.coordinator
    }
    
    fileprivate var sheetModule: NavigationModule? {
        didSet {
            if let oldValue {
                logPresentationChange("Remove sheet", oldValue)
                oldValue.tearDown()
            }
            
            if let sheetModule {
                logPresentationChange("Set sheet", sheetModule)
                sheetModule.coordinator?.start()
            }
        }
    }
    
    var presentationDetents: Set<PresentationDetent> = []
    
    /// The currently presented sheet coordinator
    /// Sheets will be presented through the NavigationSplitCoordinator if provided
    var sheetCoordinator: (any CoordinatorProtocol)? {
        if let navigationSplitCoordinator {
            return navigationSplitCoordinator.sheetCoordinator
        }
        
        return sheetModule?.coordinator
    }
    
    fileprivate var fullScreenCoverModule: NavigationModule? {
        didSet {
            if let oldValue {
                logPresentationChange("Remove fullscreen cover", oldValue)
                oldValue.tearDown()
            }
            
            if let fullScreenCoverModule {
                logPresentationChange("Set fullscreen cover", fullScreenCoverModule)
                fullScreenCoverModule.coordinator?.start()
            }
        }
    }
    
    // periphery:ignore - might be useful to have
    /// The currently presented fullscreen cover coordinator
    /// Fullscreen covers will be presented through the NavigationSplitCoordinator if provided
    var fullScreenCoverCoordinator: (any CoordinatorProtocol)? {
        if let navigationSplitCoordinator {
            return navigationSplitCoordinator.fullScreenCoverCoordinator
        }
        
        return fullScreenCoverModule?.coordinator
    }
    
    /// Billie Chat X for Mac: set when the stack shows the settings window's pages, whose × calls it.
    @ObservationIgnored var billieClosePane: (() -> Void)?
    
    fileprivate var stackModules = [NavigationModule]() {
        didSet {
            billieDismissKeyboard()
            let diffs = stackModules.difference(from: oldValue)
            diffs.forEach { change in
                switch change {
                case .insert(_, let module, _):
                    logPresentationChange("Push", module)
                    module.coordinator?.start()
                case .remove(_, let module, _):
                    logPresentationChange("Pop", module)
                    module.tearDown()
                }
            }
        }
    }
    
    /// The current navigation stack. Excludes the rootCoordinator
    var stackCoordinators: [any CoordinatorProtocol] {
        stackModules.compactMap(\.coordinator)
    }
    
    /// If this NavigationStackCoordinator will be embedded into a NavigationSplitCoordinator pass it here
    /// so that sheet presentations are done through it. Otherwise sheets will not be presented properly
    /// and dismissed automatically in compact layouts
    /// - Parameter navigationSplitCoordinator: The expected parent NavigationSplitCoordinator
    init(navigationSplitCoordinator: NavigationSplitCoordinator? = nil) {
        self.navigationSplitCoordinator = navigationSplitCoordinator
    }
    
    /// Set the coordinator to be used on the stack's root
    /// - Parameters:
    ///   - coordinator: the root coordinator
    ///   - animated: whether to animate the transition or not. Default is true
    ///   - dismissalCallback: called when this root coordinator has removed/replaced
    func setRootCoordinator(_ coordinator: (any CoordinatorProtocol)?, animated: Bool = true, dismissalCallback: (() -> Void)? = nil) {
        guard let coordinator else {
            rootModule = nil
            return
        }
        
        if rootModule?.coordinator === coordinator {
            fatalError("Cannot use the same coordinator more than once")
        }
        
        popToRoot(animated: false)
        
        var transaction = Transaction()
        transaction.disablesAnimations = !animated
        
        withTransaction(transaction) {
            rootModule = NavigationModule(coordinator, dismissalCallback: dismissalCallback)
        }
    }
    
    /// Pushes a new coordinator on the navigation stack
    /// - Parameters:
    ///   - coordinator: the coordinator to be displayed
    ///   - animated: whether to animate the transition or not. Default is true
    ///   - dismissalCallback: called when the coordinator has been popped, programatically or otherwise
    func push(_ coordinator: any CoordinatorProtocol, animated: Bool = true, dismissalCallback: (() -> Void)? = nil) {
        var transaction = Transaction()
        // The settings window swaps sections in place.
        transaction.disablesAnimations = !animated || (billieClosePane != nil && stackModules.isEmpty)
        
        withTransaction(transaction) {
            // In the settings window, a section that opens late (Screen lock, after its PIN) takes General's place.
            if billieClosePane != nil, stackModules.count == 1, stackModules.first?.coordinator is BillieGeneralPageCoordinator {
                stackModules = [NavigationModule(coordinator, dismissalCallback: dismissalCallback)]
            } else {
                stackModules.append(NavigationModule(coordinator, dismissalCallback: dismissalCallback))
            }
        }
    }
    
    /// Pop all the coordinators from the stack, returning to the root coordinator
    /// - Parameter animated: whether to animate the transition or not. Default is true
    func popToRoot(animated: Bool = true) {
        guard !stackModules.isEmpty else {
            return
        }
        
        var transaction = Transaction()
        transaction.disablesAnimations = !animated
        
        withTransaction(transaction) {
            stackModules.removeAll()
        }
    }
    
    /// Removes the last coordinator from the navigation stack
    /// - Parameter animated: whether to animate the transition or not. Default is true
    func pop(animated: Bool = true) {
        var transaction = Transaction()
        transaction.disablesAnimations = !animated
        
        withTransaction(transaction) {
            _ = stackModules.popLast()
        }
    }
    
    func pop(to coordinator: CoordinatorProtocol, animated: Bool = true) {
        if rootCoordinator === coordinator {
            popToRoot(animated: animated)
        } else if stackCoordinators.contains(where: { $0 === coordinator }) {
            var transaction = Transaction()
            transaction.disablesAnimations = !animated
            
            withTransaction(transaction) {
                while stackCoordinators.last !== coordinator, !stackCoordinators.isEmpty {
                    _ = stackModules.popLast()
                }
            }
        }
    }
    
    /// Present a sheet on top of the stack. If this NavigationStackCoordinator is embedded within a NavigationSplitCoordinator
    /// then the presentation will be proxied to the split
    /// - Parameters:
    ///   - coordinator: the coordinator to display
    ///   - animated: whether to animate the transition or not. Default is true
    ///   - dismissalCallback: called when the sheet has been dismissed, programatically or otherwise
    func setSheetCoordinator(_ coordinator: (any CoordinatorProtocol)?, animated: Bool = true, dismissalCallback: (() -> Void)? = nil) {
        if let navigationSplitCoordinator {
            navigationSplitCoordinator.setSheetCoordinator(coordinator, dismissalCallback: dismissalCallback)
            return
        }
        
        guard let coordinator else {
            sheetModule = nil
            return
        }
        
        if sheetModule?.coordinator === coordinator {
            fatalError("Cannot use the same coordinator more than once")
        }
        
        var transaction = Transaction()
        transaction.disablesAnimations = !animated
        
        withTransaction(transaction) {
            sheetModule = NavigationModule(coordinator, dismissalCallback: dismissalCallback)
        }
    }
    
    /// Present a fullscreen cover on top of the stack. If this NavigationStackCoordinator is embedded within a NavigationSplitCoordinator
    /// then the presentation will be proxied to the split
    /// - Parameters:
    ///   - coordinator: the coordinator to display
    ///   - animated: whether to animate the transition or not. Default is true
    ///   - dismissalCallback: called when the fullscreen cover has been dismissed, programatically or otherwise
    func setFullScreenCoverCoordinator(_ coordinator: (any CoordinatorProtocol)?, animated: Bool = true, dismissalCallback: (() -> Void)? = nil) {
        if let navigationSplitCoordinator {
            navigationSplitCoordinator.setFullScreenCoverCoordinator(coordinator, dismissalCallback: dismissalCallback)
            return
        }
        
        guard let coordinator else {
            fullScreenCoverModule = nil
            return
        }
        
        if fullScreenCoverModule?.coordinator === coordinator {
            fatalError("Cannot use the same coordinator more than once")
        }
        
        var transaction = Transaction()
        transaction.disablesAnimations = !animated
        
        withTransaction(transaction) {
            fullScreenCoverModule = NavigationModule(coordinator, dismissalCallback: dismissalCallback)
        }
    }
    
    // MARK: - CoordinatorProtocol
    
    func toPresentable() -> AnyView {
        AnyView(NavigationStackCoordinatorView(navigationStackCoordinator: self)
            .presentationDetents(presentationDetents))
    }
    
    /// The NavigationStack has a tendency to hold on to path items for longer than needed. We work around that by manually nilling the coordinator
    /// when a NavigationModule is dismissed. As the NavigationModule is just a wrapper multiple instances of it continuing living is of no consequence
    /// https://stackoverflow.com/questions/73885353/found-a-strange-behaviour-of-state-when-combined-to-the-new-navigation-stack/
    func stop() {
        rootModule?.tearDown()
        sheetModule?.tearDown()
        fullScreenCoverModule?.tearDown()
        
        stackModules.forEach { module in
            module.tearDown()
        }
    }
    
    // MARK: - CustomStringConvertible
    
    var description: String {
        if let rootCoordinator = rootModule?.coordinator {
            return "NavigationStackCoordinator(\(rootCoordinator))"
        } else {
            return "NavigationStackCoordinator(Empty)"
        }
    }
    
    // MARK: - Private
    
    private func logPresentationChange(_ change: String, _ module: NavigationModule) {
        if let coordinator = module.coordinator {
            MXLog.info("\(self) \(change): \(coordinator)")
        }
    }
}

private struct NavigationStackCoordinatorView: View {
    @Bindable var navigationStackCoordinator: NavigationStackCoordinator
    
    var body: some View {
        // swiftlint:disable:next prefer_element_navigation_stack
        NavigationStack(path: $navigationStackCoordinator.stackModules) {
            navigationStackCoordinator.rootModule?.coordinator?.toPresentable()
                .id(navigationStackCoordinator.rootModule?.id) // Is a nil ID ok?
                .toolbar(removing: .sidebarToggle)
                .modifier(BillieSettingsPane(close: navigationStackCoordinator.billieClosePane, isFirstPage: true))
                .navigationDestination(for: NavigationModule.self) { module in
                    module.coordinator?.toPresentable()
                        .id(module.id)
                        // Billie Chat X: the system's sidebar button never shows; BillieSidebarToggleButton
                        // shows in the split view's detail column only.
                        .toolbar(removing: .sidebarToggle)
                        .modifier(BillieSettingsPane(close: navigationStackCoordinator.billieClosePane,
                                                     isFirstPage: navigationStackCoordinator.stackModules.first == module))
                }
        }
        .sheet(item: $navigationStackCoordinator.sheetModule) { module in
            module.coordinator?.toPresentable()
                .id(module.id)
        }
        .fullScreenCover(item: $navigationStackCoordinator.fullScreenCoverModule) { module in
            module.coordinator?.toPresentable()
                .id(module.id)
        }
    }
}

/// Billie Chat X: closes the keyboard before another screen appears. A screen that appears while the keyboard
/// is still up keeps the keyboard's space at the bottom after it hides.
@MainActor
func billieDismissKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

private extension View {
    /// Billie Chat X for Mac: the chat list column's width; elsewhere the system's.
    @ViewBuilder
    func billieMacChatListWidth() -> some View {
        if ProcessInfo.processInfo.isRunningOnMac {
            navigationSplitViewColumnWidth(min: 320, ideal: 495, max: 660)
        } else {
            self
        }
    }
}
