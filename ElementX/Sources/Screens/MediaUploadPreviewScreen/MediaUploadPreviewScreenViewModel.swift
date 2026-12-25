//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

typealias MediaUploadPreviewScreenViewModelType = StateStoreViewModelV2<MediaUploadPreviewScreenViewState, MediaUploadPreviewScreenViewAction>

class MediaUploadPreviewScreenViewModel: MediaUploadPreviewScreenViewModelType, MediaUploadPreviewScreenViewModelProtocol {
    private let mediaSenders: [MediaSenderProtocol]
    private let userIndicatorController: UserIndicatorControllerProtocol
    
    private let mediaUploadingPreprocessor: MediaUploadingPreprocessor
    private var mediaURLs: [URL]
    
    private var processingTask: Task<Result<[MediaInfo], MediaUploadingPreprocessorError>, Never>
    private let clientProxy: ClientProxyProtocol
    private let galleryEnabled: Bool
    
    private var actionsSubject: PassthroughSubject<MediaUploadPreviewScreenViewModelAction, Never> = .init()
    
    var actions: AnyPublisher<MediaUploadPreviewScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(mediaURLs: [URL],
         caption: NSAttributedString?,
         title: String?,
         shouldShowCaptionWarning: Bool,
         galleryEnabled: Bool,
         mediaUploadingPreprocessor: MediaUploadingPreprocessor,
         mediaSenders: [MediaSenderProtocol],
         clientProxy: ClientProxyProtocol,
         userIndicatorController: UserIndicatorControllerProtocol) {
        self.mediaURLs = mediaURLs
        self.mediaUploadingPreprocessor = mediaUploadingPreprocessor
        self.mediaSenders = mediaSenders
        self.clientProxy = clientProxy
        self.userIndicatorController = userIndicatorController
        self.galleryEnabled = galleryEnabled
        
        // Start processing the media whilst the user is reviewing it/adding a caption.
        processingTask = Self.processMedia(at: mediaURLs, preprocessor: mediaUploadingPreprocessor, clientProxy: clientProxy)
        
        let drawableMediaIndices = ProcessInfo.processInfo.isRunningOnMac ? [] : Set(mediaURLs.indices.filter { Self.canDraw(onMediaAt: mediaURLs[$0]) })
        
        super.init(initialViewState: MediaUploadPreviewScreenViewState(mediaURLs: mediaURLs,
                                                                       title: title,
                                                                       shouldShowCaptionWarning: shouldShowCaptionWarning,
                                                                       drawableMediaIndices: drawableMediaIndices,
                                                                       bindings: .init(caption: caption ?? NSAttributedString())))
        
        if let caption, let firstURL = mediaURLs.first {
            state.bindings.billieCaptions[firstURL] = caption
        }
    }
    
    override func process(viewAction: MediaUploadPreviewScreenViewAction) {
        // Get the current caption before all the processing starts.
        let caption = state.bindings.caption.nonBlankString
        let fileCaptions = mediaURLs.map { state.bindings.billieCaptions[$0]?.nonBlankString }
        
        switch viewAction {
        case .send:
            guard !state.shouldDisableInteraction else { return }
            
            startLoading()
            
            Task { [processingTask] in
                defer { stopLoading() }
                
                let result = await processingTask.value
                guard !processingTask.isCancelled else { return }
                switch result {
                case .success(let mediaInfos):
                    let sentRoomCount = await ProcessInfo.processInfo.isRunningOnMac ? billieSendMedia(mediaInfos, captions: fileCaptions) : sendMedia(mediaInfos, caption: caption)
                    actionsSubject.send(.dismiss(sentRoomCount: sentRoomCount))
                case .failure(.maxUploadSizeUnknown):
                    showAlert(.maxUploadSizeUnknown)
                case .failure(.maxUploadSizeExceeded(let limit)):
                    showAlert(.maxUploadSizeExceeded(limit: limit))
                case .failure(let error):
                    MXLog.error("Failed processing media to upload with error: \(error)")
                    showError(label: L10n.screenMediaUploadPreviewErrorFailedProcessing)
                }
            }
        case .cancel:
            actionsSubject.send(.dismiss(sentRoomCount: nil))
        case .editedMedia(let image, let index):
            guard mediaURLs.indices.contains(index),
                  let data = image.jpegData(compressionQuality: 1.0) else {
                return
            }
            
            do {
                try data.write(to: mediaURLs[index], options: .atomic)
                reloadEditedMedia()
            } catch {
                MXLog.error("Failed writing cropped image with error: \(error)")
            }
        case .savingDrawing:
            state.shouldDisableInteraction = true
        case .savedDrawing(let index, let didDraw):
            state.shouldDisableInteraction = false
            guard didDraw, mediaURLs.indices.contains(index) else { return }
            reloadEditedMedia()
        case .billieAddFiles(let urls):
            billieSetMediaURLs(mediaURLs + urls)
        case .billieAddProviders(let providers):
            guard !state.shouldDisableInteraction else { return }
            // Send stays off until the new files are in.
            state.shouldDisableInteraction = true
            Task {
                var urls = [URL]()
                for provider in providers {
                    if let url = await provider.storeData() {
                        urls.append(url)
                    } else {
                        showError(label: L10n.screenRoomErrorFailedProcessingMedia)
                    }
                }
                state.shouldDisableInteraction = false
                billieSetMediaURLs(mediaURLs + urls)
            }
        case .billieRemoveFile(let url):
            state.bindings.billieCaptions[url] = nil
            billieSetMediaURLs(mediaURLs.filter { $0 != url })
        }
    }
    
    func stopProcessing() {
        processingTask.cancel()
    }
    
    // MARK: - Private
    
    /// Billie Chat X for Mac: changes which files are about to be sent and prepares them again.
    private func billieSetMediaURLs(_ urls: [URL]) {
        guard urls != mediaURLs else { return }
        guard !urls.isEmpty else {
            actionsSubject.send(.dismiss(sentRoomCount: nil))
            return
        }
        mediaURLs = urls
        state.mediaURLs = urls
        processingTask.cancel()
        processingTask = Self.processMedia(at: urls, preprocessor: mediaUploadingPreprocessor, clientProxy: clientProxy)
    }
    
    /// Billie Chat X for Mac: like Billie Chat, every file is its own message with its own caption.
    /// - Returns: How many senders sent at least one of the files.
    private func billieSendMedia(_ mediaInfos: [MediaInfo], captions: [String?]) async -> Int {
        var sentRoomCount = 0
        var failedCount = 0
        for mediaSender in mediaSenders {
            var sentCount = 0
            for (mediaInfo, caption) in zip(mediaInfos, captions) {
                if case .success = await mediaSender.sendMedia([mediaInfo], caption: caption, galleryEnabled: false) {
                    sentCount += 1
                } else {
                    failedCount += 1
                }
            }
            if sentCount > 0 {
                sentRoomCount += 1
            }
        }
        if failedCount > 0 {
            MXLog.error("Failed sending \(failedCount) files.")
            showError(label: L10n.screenMediaUploadPreviewErrorFailedSending)
        }
        return sentRoomCount
    }
    
    /// Reloads the preview and prepares the media again after a picture was changed on disk.
    private func reloadEditedMedia() {
        state.mediaEditVersion += 1
        
        processingTask.cancel()
        processingTask = Self.processMedia(at: mediaURLs, preprocessor: mediaUploadingPreprocessor, clientProxy: clientProxy)
    }
    
    /// Whether the media is a still picture. Markup would flatten an animated image to a single frame.
    private static func canDraw(onMediaAt url: URL) -> Bool {
        guard UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return false
        }
        return CGImageSourceGetCount(source) == 1
    }
    
    private static func processMedia(at urls: [URL],
                                     preprocessor: MediaUploadingPreprocessor,
                                     clientProxy: ClientProxyProtocol) -> Task<Result<[MediaInfo], MediaUploadingPreprocessorError>, Never> {
        Task {
            guard case let .success(maxUploadSize) = await clientProxy.maxMediaUploadSize else { return .failure(.maxUploadSizeUnknown) }
            return await preprocessor.processMedia(at: urls, maxUploadSize: maxUploadSize)
        }
    }
    
    /// Sends the media with each sender in turn, showing one error when any of them didn't send every file.
    /// - Returns: How many senders sent at least one of the files.
    private func sendMedia(_ mediaInfos: [MediaInfo], caption: String?) async -> Int {
        var sentRoomCount = 0
        var hasFailure = false
        
        for mediaSender in mediaSenders {
            switch await mediaSender.sendMedia(mediaInfos, caption: caption, galleryEnabled: galleryEnabled) {
            case .success(let sentCount) where sentCount < mediaInfos.count:
                MXLog.error("Failed sending \(mediaInfos.count - sentCount) of \(mediaInfos.count) files.")
                hasFailure = true
                sentRoomCount += 1
            case .success:
                sentRoomCount += 1
            case .failure(let error):
                MXLog.error("Failed sending media with error: \(error)")
                hasFailure = true
            }
        }
        
        if hasFailure {
            showError(label: L10n.screenMediaUploadPreviewErrorFailedSending)
        }
        return sentRoomCount
    }
    
    private static let loadingIndicatorIdentifier = "\(MediaUploadPreviewScreenViewModel.self)-Loading"
    
    private func startLoading() {
        userIndicatorController.submitIndicator(UserIndicator(id: Self.loadingIndicatorIdentifier,
                                                              type: .modal(progress: .indeterminate, interactiveDismissDisabled: false, allowsInteraction: true),
                                                              title: L10n.commonPreparing,
                                                              persistent: true),
                                                delay: .milliseconds(100))
        
        state.shouldDisableInteraction = true
    }
    
    private func stopLoading() {
        userIndicatorController.retractIndicatorWithId(Self.loadingIndicatorIdentifier)
        state.shouldDisableInteraction = false
    }
    
    private func showError(label: String) {
        userIndicatorController.submitIndicator(UserIndicator(title: label))
    }
    
    private func showAlert(_ alertType: MediaUploadPreviewAlertType) {
        switch alertType {
        case .maxUploadSizeUnknown:
            state.bindings.alertInfo = .init(id: alertType,
                                             title: L10n.commonSomethingWentWrong,
                                             message: L10n.screenMediaUploadPreviewErrorCouldNotBeUploaded,
                                             primaryButton: .init(title: L10n.actionTryAgain) { [weak self] in
                                                 guard let self else { return }
                                                 processingTask = Self.processMedia(at: mediaURLs, preprocessor: mediaUploadingPreprocessor, clientProxy: clientProxy)
                                                 process(viewAction: .send)
                                             },
                                             secondaryButton: .init(title: L10n.actionCancel, role: .cancel) { })
        case .maxUploadSizeExceeded(let limit):
            state.bindings.alertInfo = .init(id: alertType,
                                             title: L10n.screenMediaUploadPreviewErrorTooLargeTitle,
                                             message: L10n.screenMediaUploadPreviewErrorTooLargeMessage(limit.formatted(.byteCount(style: .file))),
                                             primaryButton: .init(title: L10n.actionCancel, role: .cancel) { })
        }
    }
}

extension NSAttributedString {
    var nonBlankString: String? {
        guard !string.isBlank else { return nil }
        return string
    }
}
