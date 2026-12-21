//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct ThreadTimelineScreen: View {
    @ObservedObject private var context: ThreadTimelineScreenViewModelType.Context
    @ObservedObject private var timelineContext: TimelineViewModelType.Context
    private let composerToolbar: ComposerToolbar
    @State private var isRenaming = false
    @State private var renameText = ""
    
    private var threadName: String? {
        context.viewState.threadRootEventID.flatMap { BillieThreadNames.shared.name(roomID: context.viewState.roomID, threadRootID: $0) }
    }
    
    init(context: ThreadTimelineScreenViewModelType.Context,
         timelineContext: TimelineViewModelType.Context,
         composerToolbar: ComposerToolbar) {
        self.context = context
        self.timelineContext = timelineContext
        self.composerToolbar = composerToolbar
    }
    
    var body: some View {
        TimelineView(timelineContext: timelineContext)
            .background(.compound.bgCanvasDefault)
            .toolbarRole(RoomHeaderView.toolbarRole)
            .fixesTitleViewOnCancelledPop()
            .navigationTitle(threadName ?? L10n.commonThread)
            .alert("Thread name", isPresented: $isRenaming) {
                TextField("Name this thread", text: $renameText)
                Button(L10n.actionCancel, role: .cancel) { }
                Button(L10n.actionSave) {
                    guard let rootID = context.viewState.threadRootEventID else { return }
                    let roomID = context.viewState.roomID
                    let name = renameText
                    Task { _ = await BillieThreadNames.shared.rename(roomID: roomID, threadRootID: rootID, to: name) }
                }
            } message: {
                Text("Everyone in the chat sees this name. Leave it empty to use the first message.")
            }
            .task {
                await BillieThreadNames.shared.load(roomID: context.viewState.roomID)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .toolbarBackground(.visible, for: .navigationBar) // Fix the toolbar's background.
            .navigationBarBackButtonHidden(isMessageSelectionActive)
            .timelineMediaPreview(viewModel: $context.mediaPreviewViewModel)
            .overlay(alignment: .top) {
                FloatingDateBadge(dateText: timelineContext.floatingDate?.formattedDateSeparator()) {
                    timelineContext.send(viewAction: .scrollToFirstItemForCurrentDate)
                }
                .padding(.top, 13)
            }
            .overlay(alignment: .bottomTrailing) {
                TimelineScrollButton(isHidden: !timelineContext.viewState.shouldShowScrollToBottomButton) {
                    timelineContext.send(viewAction: .scrollToBottom)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    composer
                        .padding(.top, 8)
                        .background(Color.compound.bgCanvasDefault.ignoresSafeArea())
                        .environmentObject(timelineContext)
                        .environment(\.timelineContext, timelineContext)
                        // Make sure the reply header honours the hideTimelineMedia setting too.
                        .environment(\.shouldAutomaticallyLoadImages, !timelineContext.viewState.hideTimelineMedia)
                        .collapsedInPlace(isMessageSelectionActive)
                    
                    if isMessageSelectionActive {
                        TimelineMessageSelectionActionBar(context: timelineContext)
                    }
                }
            }
            .particleEffect(timelineContext.viewState.particleEffect)
    }
    
    private var isMessageSelectionActive: Bool {
        timelineContext.viewState.messageSelection.isActive
    }
    
    @ViewBuilder
    private var composer: some View {
        if context.viewState.canSendMessage {
            composerToolbar
        } else {
            ComposerDisabledView()
        }
    }
    
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // .principal + .primaryAction works better than .navigation leading + trailing
        // as the latter disables interaction in the action button for rooms with long names
        ToolbarItem(placement: .principal) {
            RoomHeaderView(roomName: threadName ?? L10n.commonThread,
                           roomSubtitle: context.viewState.roomTitle,
                           roomAvatar: context.viewState.roomAvatar,
                           dmRecipientDetails: context.viewState.dmRecipientDetails,
                           roomHistorySharingState: context.viewState.roomHistorySharingState,
                           mediaProvider: context.mediaProvider) {
                // Billie Chat: tap the title to name the thread.
                renameText = threadName ?? ""
                isRenaming = context.viewState.threadRootEventID != nil
            }
        }
        
        if isMessageSelectionActive {
            TimelineMessageSelectionToolbar {
                timelineContext.send(viewAction: .clearMessageSelection)
            }
        }
    }
}
