//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AsyncAlgorithms
import Combine
import SwiftUI

typealias SearchScreenViewModelType = StateStoreViewModelV2<SearchScreenViewState, SearchScreenViewAction>

class SearchScreenViewModel: SearchScreenViewModelType, SearchScreenViewModelProtocol {
    /// The number of entries kept in the search history.
    private static let maximumBreadcrumbCount = 25
    
    private let roomSummaryProvider: RoomSummaryProviderProtocol
    private let clientProxy: ClientProxyProtocol
    private let searchService: SearchServiceProxyProtocol
    private let userIndicatorController: UserIndicatorControllerProtocol
    private let userSettings: UserSettings
    private var searchQueryObservationTask: Task<Void, Never>?
    private var searchModeObservationTask: Task<Void, Never>?
    private var loadingObservationTask: Task<Void, Never>?
    private var setQueryTask: Task<Void, Never>?
    private var peopleSearchTask: Task<Void, Never>?
    private var directorySearchTask: Task<Void, Never>?
    private var mediaSearch: SearchScreenMediaSearch?
    /// Index results before the In, Has and Mentions checks, kept so a check can be re-run.
    private var unfilteredResults = [SearchServiceResult]()
    /// Pages fetched in a row because the checks removed most results; reset per query.
    private var automaticPageCount = 0
    private static let maximumAutomaticPages = 10
    private static let minimumResultCount = 20
    
    private let actionsSubject: PassthroughSubject<SearchScreenViewModelAction, Never> = .init()
    var actionsPublisher: AnyPublisher<SearchScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(roomSummaryProvider: RoomSummaryProviderProtocol,
         userSession: UserSessionProtocol,
         userIndicatorController: UserIndicatorControllerProtocol,
         initialSearchQuery: String = "",
         initialSearchMode: SearchScreenMode = .rooms) {
        self.roomSummaryProvider = roomSummaryProvider
        clientProxy = userSession.clientProxy
        searchService = userSession.clientProxy.searchService
        self.userIndicatorController = userIndicatorController
        userSettings = userSession.userSettings
        
        super.init(initialViewState: SearchScreenViewState(bindings: .init(searchQuery: initialSearchQuery, searchMode: initialSearchMode)),
                   mediaProvider: userSession.mediaProvider)
        
        roomSummaryProvider.roomListPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] summaries in
                self?.updateRooms(with: summaries)
            }
            .store(in: &cancellables)
        
        searchService.resultsPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] results in
                guard let self else { return }
                // A previous query's fetch can complete after the field was cleared; drop its late results.
                guard state.isSearching, mediaSearch == nil else {
                    if !state.isSearching { state.messages = [] }
                    return
                }
                unfilteredResults = results
                showIndexResults()
            }
            .store(in: &cancellables)
        
        // The room list is empty on a cold start, so the room breadcrumbs are re-resolved as it loads.
        userSettings.account.searchBreadcrumbsPublisher
            .combineLatest(clientProxy.staticRoomSummaryProvider.roomListPublisher)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] storedBreadcrumbs, _ in
                guard let self else { return }
                let breadcrumbs = makeBreadcrumbs(from: storedBreadcrumbs)
                guard breadcrumbs != state.breadcrumbs else { return }
                state.breadcrumbs = breadcrumbs
            }
            .store(in: &cancellables)
        
        // Billie Chat X: "Search messages for …" from the chat list.
        NotificationCenter.default.publisher(for: .billieSearchMessages)
            .compactMap { notification in
                BillieQuickSearch.query(from: notification).map { ($0, BillieQuickSearch.roomID(from: notification)) }
            }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] query, roomID in
                guard let self else { return }
                state.bindings.searchMode = .messages
                if let roomID { process(viewAction: .updateFilters(SearchScreenFilters(roomIDs: [roomID]))) }
                state.bindings.searchQuery = query
            }
            .store(in: &cancellables)
        
        searchService.paginationStatePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] paginationState in
                self?.state.isLoadingMessages = paginationState == .loading
            }
            .store(in: &cancellables)
        
        // Room search is fast so it reacts to every keystroke; message search debounces inside updateFilter.
        let searchQueryStream = context.observe(\.viewState.bindings.searchQuery).removeDuplicates()
        searchQueryObservationTask = Task { [weak self] in
            for await searchQuery in searchQueryStream {
                self?.updateFilter(for: searchQuery)
            }
        }
        
        // Re-run the search when switching tabs so the newly active tab reflects the current query.
        let searchModeStream = context.observe(\.viewState.bindings.searchMode).removeDuplicates()
        searchModeObservationTask = Task { [weak self] in
            for await searchMode in searchModeStream {
                guard let self else { return }
                // Opening the messages tab signals the user actually wants history to be searchable.
                if searchMode == .messages {
                    clientProxy.startSearchBackfill(strategy: .foreground)
                }
                updateFilter(for: state.bindings.searchQuery)
            }
        }
        
        // Flip the loading indicator on the moment the user starts typing, ahead of the debounced
        // message query above, so the empty state doesn't flash while the first search is still pending.
        let loadingQueryStream = context.observe(\.viewState.bindings.searchQuery).removeDuplicates()
        loadingObservationTask = Task { [weak self] in
            for await searchQuery in loadingQueryStream {
                self?.setActiveTabLoading(!searchQuery.isEmpty)
            }
        }
        
        updateRooms(with: roomSummaryProvider.roomListPublisher.value)
        state.breadcrumbs = makeBreadcrumbs(from: userSettings.account.searchBreadcrumbs)
        
        clientProxy.staticRoomSummaryProvider.roomListPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] summaries in
                self?.updateFilterChoices(with: summaries)
            }
            .store(in: &cancellables)
    }
    
    isolated deinit {
        searchQueryObservationTask?.cancel()
        searchModeObservationTask?.cancel()
        loadingObservationTask?.cancel()
        setQueryTask?.cancel()
        peopleSearchTask?.cancel()
        directorySearchTask?.cancel()
    }
    
    // MARK: - Public
    
    override func process(viewAction: SearchScreenViewAction) {
        MXLog.info("View model: received view action: \(viewAction)")
        
        switch viewAction {
        case .appeared:
            // The provider is shared, so other consumers may have changed its filter while we were off-screen.
            // Re-apply ours on every appearance to keep the displayed results in sync with the query.
            updateFilter(for: state.bindings.searchQuery, forced: true)
        case .submitQuery:
            guard !state.bindings.searchQuery.isEmpty else { return }
            recordBreadcrumb(.query(state.bindings.searchQuery))
        case .selectRoom(let roomID):
            recordBreadcrumb(.room(roomID: roomID))
            actionsSubject.send(.presentRoom(roomID: roomID, eventID: nil))
        case .selectMessage(let roomID, let eventID):
            recordBreadcrumb(.room(roomID: roomID))
            actionsSubject.send(.presentRoom(roomID: roomID, eventID: eventID))
        case .removeBreadcrumb(let breadcrumb):
            removeBreadcrumb(breadcrumb)
        case .clearBreadcrumbs:
            userSettings.account.searchBreadcrumbs = []
        case .reachedTop:
            if state.bindings.searchMode == .rooms {
                updateVisibleRange(edge: .top)
            }
        case .reachedBottom:
            switch state.bindings.searchMode {
            case .rooms:
                updateVisibleRange(edge: .bottom)
            case .messages:
                guard mediaSearch == nil else { return }
                Task { await searchService.paginate() }
            }
        case .cancel:
            actionsSubject.send(.cancel)
        case .updateFilters(let filters):
            state.filters = filters
            if !filters.isEmpty {
                state.bindings.searchMode = .messages
            }
            updateFilter(for: state.bindings.searchQuery, forced: true)
        case .searchPeople(let term):
            searchPeople(term)
        case .searchFurtherBack:
            searchFurtherBack()
        case .selectPerson(let userID):
            Task { await openDirectChat(with: userID) }
        }
    }
    
    // MARK: - Private
    
    private func updateFilter(for searchQuery: String, forced: Bool = false) {
        guard state.isSearching else {
            // Supersede any in-flight query so its results can't land after a newer one's.
            setQueryTask?.cancel()
            state.searchedQueries.removeAll()
            roomSummaryProvider.setFilter(.excludeAll)
            directorySearchTask?.cancel()
            state.directoryPeople = []
            state.messages = []
            mediaSearch = nil
            state.mediaSearchInfo = nil
            return
        }
        
        // Only search the active tab. Room search is fast while message search is slow, so we
        // avoid one blocking the other; the other tab is (re)searched when it becomes active.
        let mode = state.bindings.searchMode
        // Skip a tab that already ran this query (e.g. switching back and forth) unless forced.
        let searchKey = mode == .messages ? state.searchKey : searchQuery
        guard forced || state.searchedQueries[mode] != searchKey else { return }
        
        setQueryTask?.cancel()
        setActiveTabLoading(true)
        switch mode {
        case .rooms:
            state.searchedQueries[mode] = searchQuery
            roomSummaryProvider.setFilter(searchQuery.isEmpty ? .excludeAll : .search(query: searchQuery))
            searchDirectory(for: searchQuery)
        case .messages:
            let filters = state.filters
            mediaSearch = nil
            state.mediaSearchInfo = nil
            automaticPageCount = 0
            setQueryTask = Task { [weak self] in
                // Debounce message queries; superseded keystrokes cancel this before it commits.
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled else { return }
                state.searchedQueries[mode] = searchKey
                if filters.needsMediaSearch {
                    await runMediaSearch(term: searchQuery, filters: filters)
                    return
                }
                let query = filters.isEmpty ? searchQuery : SearchScreenQueryBuilder.query(term: searchQuery, filters: filters)
                if case .failure = await searchService.setQuery(query), !Task.isCancelled {
                    userIndicatorController.submitIndicator(.init(title: L10n.errorUnknown))
                }
            }
        }
    }
    
    // MARK: Filters
    
    /// Shows the index results that pass the In, Has and Mentions checks, fetching more pages while too few do.
    private func showIndexResults() {
        let filters = state.filters
        let passing = unfilteredResults.filter { result in
            filters.isEmpty || SearchScreenResultFilter.matches(roomID: result.roomID,
                                                                body: result.textBody,
                                                                formattedBodyHTML: result.formattedBodyHTML,
                                                                isMedia: result.isMedia,
                                                                filters: filters)
        }
        state.messages = passing.map(makeMessage)
        
        guard !filters.isEmpty,
              passing.count < Self.minimumResultCount,
              automaticPageCount < Self.maximumAutomaticPages,
              searchService.paginationStatePublisher.value == .idle(endReached: false) else {
            return
        }
        automaticPageCount += 1
        Task { await searchService.paginate() }
    }
    
    private func makeMessage(_ result: SearchServiceResult) -> SearchScreenMessage {
        SearchScreenMessage(result,
                            roomSummary: clientProxy.roomSummaryForIdentifier(result.roomID),
                            isOutgoing: result.sender.id == clientProxy.userID)
    }
    
    private func runMediaSearch(term: String, filters: SearchScreenFilters) async {
        let search = SearchScreenMediaSearch(clientProxy: clientProxy, searchService: searchService, messageTypes: filters.mediaMessageTypes)
        mediaSearch = search
        state.messages = []
        state.isLoadingMessages = true
        let roomIDs = filters.roomIDs.isEmpty ? Array(state.filterRooms.prefix(SearchScreenMediaSearch.defaultRoomLimit).map(\.id)) : filters.roomIDs
        state.mediaSearchInfo = .init(roomCount: roomIDs.count, canLoadMore: false, isLoading: true)
        await search.start(roomIDs: roomIDs)
        guard mediaSearch === search, !Task.isCancelled else { return }
        showMediaResults(term: term, filters: filters)
    }
    
    private func showMediaResults(term: String, filters: SearchScreenFilters) {
        guard let mediaSearch else { return }
        state.messages = mediaSearch.results(term: term, filters: filters).map(makeMessage)
        state.isLoadingMessages = false
        state.mediaSearchInfo = .init(roomCount: mediaSearch.roomCount, canLoadMore: mediaSearch.canLoadMore, isLoading: false)
    }
    
    private func searchFurtherBack() {
        guard let mediaSearch else { return }
        let term = state.bindings.searchQuery
        let filters = state.filters
        state.mediaSearchInfo?.isLoading = true
        Task { [weak self] in
            await mediaSearch.loadMore()
            guard let self, self.mediaSearch === mediaSearch else { return }
            showMediaResults(term: term, filters: filters)
        }
    }
    
    private func updateFilterChoices(with summaries: [RoomSummary]) {
        let joined = summaries.filter(\.isJoined)
        state.filterRooms = joined.map(SearchScreenRoom.init)
        // Until the user types a name, suggest the people from direct chats.
        if peopleSearchTask == nil {
            var seen = Set<String>()
            state.filterPeople = joined.filter(\.isDirect).flatMap(\.heroes).filter { seen.insert($0.id).inserted }
        }
    }
    
    private func searchPeople(_ term: String) {
        peopleSearchTask?.cancel()
        let trimmed = term.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            peopleSearchTask = nil
            updateFilterChoices(with: clientProxy.staticRoomSummaryProvider.roomListPublisher.value)
            return
        }
        peopleSearchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard let self, !Task.isCancelled else { return }
            if case .success(let results) = await clientProxy.searchUsers(searchTerm: trimmed, limit: 30), !Task.isCancelled {
                state.filterPeople = results.results
            }
        }
    }
    
    /// Billie Chat X: looks the query up in the server's user directory (everyone on matrix.billease.ph).
    private func searchDirectory(for query: String) {
        directorySearchTask?.cancel()
        let term = query.trimmingCharacters(in: .whitespaces)
        guard term.count >= 2 else {
            state.directoryPeople = []
            return
        }
        directorySearchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, !Task.isCancelled else { return }
            guard case .success(let results) = await clientProxy.searchUsers(searchTerm: term, limit: 20), !Task.isCancelled else { return }
            state.directoryPeople = results.results.filter { $0.id != clientProxy.userID }
        }
    }
    
    /// Opens the direct chat with the person, starting one if there isn't one yet.
    private func openDirectChat(with userID: String) async {
        if case .success(let roomID?) = clientProxy.directRoomForUserID(userID) {
            actionsSubject.send(.presentRoom(roomID: roomID, eventID: nil))
            return
        }
        let indicatorID = "\(Self.self)-StartChat"
        userIndicatorController.submitIndicator(UserIndicator(id: indicatorID, type: .modal(progress: .indeterminate, interactiveDismissDisabled: true, allowsInteraction: false), title: L10n.commonLoading, persistent: true))
        defer { userIndicatorController.retractIndicatorWithId(indicatorID) }
        switch await clientProxy.createRoom(.directRoom(userID: userID)) {
        case .success(let roomID):
            actionsSubject.send(.presentRoom(roomID: roomID, eventID: nil))
        case .failure(let error):
            MXLog.error("Failed starting a direct chat: \(error)")
            userIndicatorController.submitIndicator(UserIndicator(title: L10n.screenStartChatErrorStartingChat, icon: \.close))
        }
    }
    
    private func makeBreadcrumbs(from storedBreadcrumbs: [SearchBreadcrumb]) -> [SearchScreenBreadcrumb] {
        storedBreadcrumbs.compactMap { breadcrumb in
            switch breadcrumb {
            case .query(let query):
                return .query(query)
            case .room(let roomID):
                // Drop rooms the user has since left or is only invited to, we've got nothing to show for them.
                guard let summary = clientProxy.roomSummaryForIdentifier(roomID), summary.isJoined else { return nil }
                return .room(SearchScreenRoom(summary))
            }
        }
    }
    
    /// Moves the breadcrumb to the top of the history, adding it if needed.
    private func recordBreadcrumb(_ breadcrumb: SearchBreadcrumb) {
        var breadcrumbs = userSettings.account.searchBreadcrumbs
        breadcrumbs.removeAll { $0 == breadcrumb }
        breadcrumbs.insert(breadcrumb, at: 0)
        
        userSettings.account.searchBreadcrumbs = Array(breadcrumbs.prefix(Self.maximumBreadcrumbCount))
    }
    
    private func removeBreadcrumb(_ breadcrumb: SearchScreenBreadcrumb) {
        let storedBreadcrumb: SearchBreadcrumb = switch breadcrumb {
        case .query(let query): .query(query)
        case .room(let room): .room(roomID: room.id)
        }
        userSettings.account.searchBreadcrumbs.removeAll { $0 == storedBreadcrumb }
    }
    
    private func setActiveTabLoading(_ isLoading: Bool) {
        switch state.bindings.searchMode {
        case .rooms:
            state.isLoadingRooms = isLoading
        case .messages:
            state.isLoadingMessages = isLoading
        }
    }
    
    private func updateRooms(with summaries: [RoomSummary]) {
        // The list has caught up with the current filter, so we're no longer waiting on results.
        state.isLoadingRooms = false
        state.rooms = summaries.map(SearchScreenRoom.init)
    }
    
    /// The actual range values don't matter as long as they contain the lower
    /// or upper bounds. updateVisibleRange is a hybrid API that powers both
    /// sliding sync visible range update and list paginations.
    /// For lists other than the home screen one we don't care about visible ranges,
    /// we just need the respective bounds to be there to trigger a next page load or
    /// a reset to just one page.
    private func updateVisibleRange(edge: UIRectEdge) {
        switch edge {
        case .top:
            roomSummaryProvider.updateVisibleRange(0..<0)
        case .bottom:
            let roomCount = roomSummaryProvider.roomListPublisher.value.count
            roomSummaryProvider.updateVisibleRange(roomCount..<roomCount)
        default:
            break
        }
    }
}
