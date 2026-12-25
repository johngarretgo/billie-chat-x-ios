//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import AVKit
import Compound
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Billie Chat X for Mac: what's about to be sent. One file shows large, with its caption in the bar below;
/// several show as cards, each with its own caption, as in Billie Chat.
/// (Quick Look can't be embedded in a Mac window, so Element X only showed the file's name there.)
struct BillieMacUploadPreview: View {
    @Bindable var context: MediaUploadPreviewScreenViewModel.Context
    
    var body: some View {
        let urls = context.viewState.mediaURLs
        Group {
            if urls.count == 1, let url = urls.first {
                BillieMacUploadItem(url: url)
                    .id("\(url.absoluteString)-\(context.viewState.mediaEditVersion)")
                    .padding(16)
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(urls, id: \.self) { url in
                            BillieMacUploadCard(context: context, url: url)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
        .onDrop(of: ["public.item", "public.file-url"], isTargeted: nil) { providers in
            let supported = providers.filter(\.isSupportedForPasteOrDrop)
            guard !supported.isEmpty else { return false }
            context.send(viewAction: .billieAddProviders(supported))
            return true
        }
    }
}

/// The bar under the files: add more, the caption (when there's one file) and Send.
struct BillieMacUploadBar<Warning: View>: View {
    @Bindable var context: MediaUploadPreviewScreenViewModel.Context
    @ViewBuilder let captionWarning: () -> Warning
    
    @State private var isPickingFiles = false
    
    var body: some View {
        HStack(spacing: 12) {
            Button { isPickingFiles = true } label: {
                CompoundIcon(\.plus)
                    .foregroundStyle(.compound.iconPrimary)
                    .frame(width: 36, height: 36)
                    .background(.compound.bgSubtleSecondary, in: .circle)
            }
            .buttonStyle(.plain)
            .help("Add files")
            .accessibilityLabel("Add files")
            
            if context.viewState.mediaURLs.count == 1, let url = context.viewState.mediaURLs.first {
                HStack(spacing: 6) {
                    BillieMacUploadCaption(context: context, url: url, isFocusedAtStart: true)
                    captionWarning()
                }
                .messageComposerStyle()
            } else {
                Text("Each file is sent as its own message.")
                    .font(.compound.bodySM)
                    .foregroundStyle(.compound.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                captionWarning()
            }
            
            SendButton { context.send(viewAction: .send) }
                .accessibilityLabel(L10n.actionSend)
                .accessibilityIdentifier(A11yIdentifiers.mediaUploadPreviewScreen.send)
        }
        .fileImporter(isPresented: $isPickingFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            let copies = urls.compactMap { url in
                let isScoped = url.startAccessingSecurityScopedResource()
                defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    return try FileManager.default.billieMoveToUniqueFolder(FileManager.default.copyFileToTemporaryDirectory(file: url))
                } catch {
                    MXLog.error("Upload preview: a picked file could not be copied: \(error)")
                    return nil
                }
            }
            context.send(viewAction: .billieAddFiles(copies))
        }
    }
}

private struct BillieMacUploadCard: View {
    @Bindable var context: MediaUploadPreviewScreenViewModel.Context
    let url: URL
    
    private var isImage: Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
    }
    
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            BillieMacUploadThumbnail(url: url)
                .id("\(url.absoluteString)-\(context.viewState.mediaEditVersion)")
            
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(url.lastPathComponent)
                            .font(.compound.bodyMDSemibold)
                            .foregroundStyle(.compound.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if let size = BillieUploadImage.fileSize(url) {
                            Text(size)
                                .font(.compound.bodySM)
                                .foregroundStyle(.compound.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    
                    if isImage {
                        iconButton(\.crop, label: "Crop") {
                            guard let index = context.viewState.mediaURLs.firstIndex(of: url) else { return }
                            context.presentedEditor = .crop(index: index)
                        }
                    }
                    iconButton(\.close, label: "Remove") {
                        context.send(viewAction: .billieRemoveFile(url))
                    }
                }
                
                BillieMacUploadCaption(context: context, url: url, isFocusedAtStart: url == context.viewState.mediaURLs.first)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(.compound.bgCanvasDefault, in: .rect(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(Color.compound.borderInteractiveSecondary.opacity(0.6), lineWidth: 1)
                    }
            }
        }
        .padding(12)
        .background(.compound.bgSubtleSecondary, in: .rect(cornerRadius: 12))
    }
    
    private func iconButton(_ icon: KeyPath<CompoundIcons, Image>, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            CompoundIcon(icon, size: .small, relativeTo: .compound.bodyMD)
                .foregroundStyle(.compound.iconSecondary)
                .frame(width: 30, height: 30)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel("\(label) \(url.lastPathComponent)")
    }
}

/// One file's caption. Return sends everything, Shift-Return starts a new line, and pasted files are added.
private struct BillieMacUploadCaption: View {
    @Bindable var context: MediaUploadPreviewScreenViewModel.Context
    let url: URL
    let isFocusedAtStart: Bool
    
    @State private var presendCallback: (() -> Void)?
    @State private var selectedRange = NSRange(location: 0, length: 0)
    @FocusState private var isFocused: Bool
    
    var body: some View {
        MessageComposerTextField(placeholder: L10n.richTextEditorComposerCaptionPlaceholder,
                                 text: Binding { context.billieCaptions[url] ?? NSAttributedString() } set: { context.billieCaptions[url] = $0 },
                                 presendCallback: $presendCallback,
                                 selectedRange: $selectedRange,
                                 maxHeight: 120) { key in
            switch key {
            case .keyboardReturnOrEnter:
                context.send(viewAction: .send)
            case .keyboardEscape:
                context.send(viewAction: .cancel)
            default:
                break
            }
        } pasteHandler: { providers in
            context.send(viewAction: .billieAddProviders(providers))
        }
        .focused($isFocused)
        .onAppear {
            if isFocusedAtStart {
                isFocused = true
            }
        }
    }
}

private struct BillieMacUploadItem: View {
    let url: URL
    
    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @State private var hasLoaded = false
    
    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: image.size.width, maxHeight: image.size.height)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityLabel(L10n.a11yPhotoPreview)
            } else if let player {
                VideoPlayer(player: player)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityLabel(L10n.a11yVideoPreview)
            } else if hasLoaded {
                fileDetails
            } else {
                ProgressView()
            }
        }
        .task {
            let type = UTType(filenameExtension: url.pathExtension)
            if type?.conforms(to: .image) == true {
                image = await BillieUploadImage.load(url, maxPixelSize: 2048)
            } else if type?.conforms(to: .movie) == true || type?.conforms(to: .video) == true {
                player = AVPlayer(url: url)
            }
            hasLoaded = true
        }
        .onDisappear { player?.pause() }
    }
    
    private var fileDetails: some View {
        let kind = BillieFileKind(fileExtension: url.pathExtension.lowercased())
        return VStack(spacing: 12) {
            Image(systemName: kind.symbol)
                .font(.system(size: 56))
                .foregroundStyle(kind.tint)
            Text(url.lastPathComponent)
                .font(.compound.bodyLGSemibold)
                .foregroundStyle(.compound.textPrimary)
                .multilineTextAlignment(.center)
            if let size = BillieUploadImage.fileSize(url) {
                Text(size)
                    .font(.compound.bodyMD)
                    .foregroundStyle(.compound.textSecondary)
            }
        }
    }
}

private struct BillieMacUploadThumbnail: View {
    let url: URL
    
    @State private var image: UIImage?
    
    var body: some View {
        let kind = BillieFileKind(fileExtension: url.pathExtension.lowercased())
        ZStack {
            Color.compound.bgCanvasDefault
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: kind.symbol).font(.system(size: 30)).foregroundStyle(kind.tint)
            }
        }
        .frame(width: 96, height: 96)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .task {
            guard UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true else { return }
            image = await BillieUploadImage.load(url, maxPixelSize: 400)
        }
    }
}

private nonisolated enum BillieUploadImage {
    static func fileSize(_ url: URL) -> String? {
        guard let size = try? FileManager.default.sizeForItem(at: url) else { return nil }
        return Int64(size).formatted(.byteCount(style: .file))
    }
    
    /// Decodes the picture at a reduced size, off the main thread.
    @concurrent
    static func load(_ url: URL, maxPixelSize: Int) async -> UIImage? {
        let options: [CFString: Any] = [kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            MXLog.error("Upload preview: the picture could not be read.")
            return nil
        }
        return UIImage(cgImage: image)
    }
}
