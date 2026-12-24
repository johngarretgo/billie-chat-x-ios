//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct FileRoomTimelineView: View {
    @Environment(\.timelineContext) private var context
    let timelineItem: FileRoomTimelineItem
    
    var body: some View {
        TimelineStyler(timelineItem: timelineItem) {
            MediaFileRoomTimelineContent(filename: timelineItem.content.filename,
                                         fileSize: timelineItem.content.fileSize,
                                         caption: timelineItem.content.caption,
                                         formattedCaption: timelineItem.content.formattedCaption,
                                         trailingReservedSize: timelineItem.trailingReservedSize,
                                         shouldBoost: timelineItem.shouldBoost,
                                         contentScannerService: context?.contentScannerService,
                                         mediaSource: timelineItem.content.source,
                                         thumbnailSource: timelineItem.content.thumbnailSource) {
                context?.send(viewAction: .mediaTapped(itemID: timelineItem.id))
            }
            .billieDragToFinder(source: timelineItem.content.source, filename: timelineItem.content.filename, mediaProvider: context?.mediaProvider)
            .accessibilityLabel(L10n.commonFile)
        }
    }
}

// MARK: Content

struct MediaFileRoomTimelineContent: View {
    let filename: String
    let fileSize: UInt?
    let caption: String?
    let formattedCaption: AttributedString?
    var trailingReservedSize: CGSize = .zero
    var shouldBoost = false
    var isAudioFile = false
    var contentScannerService: ContentScannerServiceProtocol?
    var mediaSource: MediaSourceProxy?
    var thumbnailSource: MediaSourceProxy?
    
    private var fileDescription: String {
        var fileDescription = "\(filename.validatedFileExtension.uppercased())"
        if let fileSize {
            fileDescription += " (\(fileSize.formatted(.byteCount(style: .file))))"
        }
        return fileDescription
    }
    
    var onMediaTap: (() -> Void)?
    
    private var icon: KeyPath<CompoundIcons, Image> {
        isAudioFile ? \.audio : \.attachment
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ContentScanningView(contentScannerService: contentScannerService,
                                mediaSource: mediaSource,
                                thumbnailSource: thumbnailSource) {
                if let onMediaTap {
                    filePreview(isScanning: false)
                        .onTapGesture(perform: onMediaTap)
                } else {
                    filePreview(isScanning: false)
                }
            } scanningContent: {
                filePreview(isScanning: true)
            } unsafeContent: { failure in
                ContentScanningFailureView(failure: failure)
            }
            
            if let formattedCaption {
                FormattedBodyText(attributedString: formattedCaption,
                                  trailingReservedSize: trailingReservedSize,
                                  boostFontSize: shouldBoost)
            } else if let caption {
                FormattedBodyText(text: caption,
                                  trailingReservedSize: trailingReservedSize,
                                  boostFontSize: shouldBoost)
            }
        }
    }
    
    func filePreview(isScanning: Bool) -> some View {
        BillieFileCard(filename: filename, fileSize: fileSize, isAudioFile: isAudioFile, isScanning: isScanning)
    }
}

/// Billie Chat's file card: a tile coloured by file kind, the name, its type and size, and a download button.
struct BillieFileCard: View {
    let filename: String
    let fileSize: UInt?
    var isAudioFile = false
    var isScanning = false
    
    private var fileExtension: String {
        let ext = (filename as NSString).pathExtension.uppercased()
        return ext.count <= 5 ? ext : ""
    }
    
    private var details: String {
        let size = fileSize.map { $0.formatted(.byteCount(style: .file)) }
        return [fileExtension.isEmpty ? nil : fileExtension, size].compactMap(\.self).joined(separator: " · ")
    }
    
    private var kind: BillieFileKind {
        isAudioFile ? .media("waveform") : BillieFileKind(fileExtension: fileExtension.lowercased())
    }
    
    var body: some View {
        HStack(spacing: 12) {
            tile
            VStack(alignment: .leading, spacing: 2) {
                Text(filename)
                    .font(.compound.bodyMDSemibold)
                    .foregroundStyle(.compound.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if !details.isEmpty {
                    Text(details)
                        .font(.compound.bodySM)
                        .foregroundStyle(.compound.textSecondary)
                        .monospacedDigit()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "arrow.down.to.line")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.compound.iconSecondary)
                .frame(width: 34, height: 34)
                .background(.compound.bgSubtleSecondary, in: Circle())
                .accessibilityHidden(true)
        }
        .padding(10)
        .padding(.trailing, 2)
        .frame(maxWidth: 380, alignment: .leading)
        .background(.compound.bgCanvasDefault, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.compound.borderInteractiveSecondary.opacity(0.55), lineWidth: 1))
        .shadow(color: .black.opacity(0.04), radius: 1, y: 1)
    }
    
    private var tile: some View {
        VStack(spacing: 1) {
            if isScanning {
                ProgressView()
                    .tint(.white)
            } else {
                Image(systemName: kind.symbol)
                    .font(.system(size: 18, weight: .semibold))
                if !fileExtension.isEmpty {
                    Text(fileExtension)
                        .font(.system(size: 8.5, weight: .bold))
                        .tracking(0.3)
                        .lineLimit(1)
                }
            }
        }
        .foregroundStyle(.white)
        .frame(width: 44, height: 44)
        .background(kind.tint, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// A file's kind, for its tile: the same colours as Billie Chat's file cards.
enum BillieFileKind: Equatable {
    case word, sheet, pdf, slides, archive, text, other
    case media(String)
    
    init(fileExtension ext: String) {
        switch ext {
        case "doc", "docx", "odt", "pages", "rtf": self = .word
        case "xls", "xlsx", "xlsm", "ods", "csv", "numbers": self = .sheet
        case "pdf": self = .pdf
        case "ppt", "pptx", "key", "odp": self = .slides
        case "zip", "rar", "7z", "gz", "tar": self = .archive
        case "txt", "md", "json", "log", "html", "htm", "xml": self = .text
        case "png", "jpg", "jpeg", "gif", "heic", "webp": self = .media("photo.fill")
        case "mp4", "mov", "m4v", "webm": self = .media("film.fill")
        case "mp3", "m4a", "wav", "ogg", "aac": self = .media("waveform")
        default: self = .other
        }
    }
    
    var symbol: String {
        switch self {
        case .word: "doc.text.fill"
        case .sheet: "tablecells.fill"
        case .pdf: "doc.richtext.fill"
        case .slides: "rectangle.on.rectangle.angled.fill"
        case .archive: "doc.zipper"
        case .text: "doc.plaintext.fill"
        case .other: "doc.fill"
        case .media(let symbol): symbol
        }
    }
    
    var tint: Color {
        switch self {
        case .word: Color(red: 0x2B / 255, green: 0x6C / 255, blue: 0xD8 / 255)
        case .sheet: Color(red: 0x1F / 255, green: 0x8A / 255, blue: 0x4C / 255)
        case .pdf: Color(red: 0xE0 / 255, green: 0x43 / 255, blue: 0x3A / 255)
        case .slides: Color(red: 0xE0 / 255, green: 0x6A / 255, blue: 0x2C / 255)
        case .archive: Color(red: 0xB7 / 255, green: 0x79 / 255, blue: 0x1F / 255)
        case .media: Color(red: 0x8B / 255, green: 0x5C / 255, blue: 0xF6 / 255)
        case .text: Color(red: 0x4B / 255, green: 0x55 / 255, blue: 0x63 / 255)
        case .other: Color(red: 0x6B / 255, green: 0x72 / 255, blue: 0x80 / 255)
        }
    }
}

/// The rounded icon badge used as the leading accessory of a file/audio row, either showing the
/// file-type icon or a scanning spinner.
struct FileTypeIconView: View {
    let icon: KeyPath<CompoundIcons, Image>
    var isScanning = false
    
    var body: some View {
        Group {
            if isScanning {
                ProgressView()
                    .scaledFrame(size: CompoundIcon.Size.medium.value, relativeTo: .compound.bodyLG)
            } else {
                CompoundIcon(icon)
                    .foregroundColor(.compound.iconPrimary)
            }
        }
        .scaledPadding(6)
        .background(.compound.iconOnSolidPrimary,
                    in: RoundedRectangle(cornerRadius: 4))
    }
}

// MARK: - Previews

struct FileRoomTimelineView_Previews: PreviewProvider, TestablePreview {
    static let viewModel = TimelineViewModel.mock
    static let scanningViewModel = TimelineViewModel.mock(contentScannerService: ContentScannerServiceMock(.init(scanResult: nil)))
    static let unsafeViewModel = TimelineViewModel.mock(contentScannerService: ContentScannerServiceMock(.init(scanResult: false)))
    
    static var previews: some View {
        VStack(spacing: 20.0) {
            FileRoomTimelineView(timelineItem: makeItem(filename: "document.pdf"))
            
            FileRoomTimelineView(timelineItem: makeItem(filename: "document.pdf",
                                                        fileSize: 3 * 1024 * 1024))
            
            FileRoomTimelineView(timelineItem: makeItem(filename: "very very very very long named document.pdf",
                                                        fileSize: 3 * 1024 * 1024))
            
            FileRoomTimelineView(timelineItem: makeItem(filename: "spreadsheet.xlsx",
                                                        fileSize: 17 * 1024,
                                                        caption: "The important figures you asked me to send over."))
            
            FileRoomTimelineView(timelineItem: makeItem(filename: "document.txt",
                                                        fileSize: 456,
                                                        caption: "Plain caption",
                                                        formattedCaption: "Formatted caption"))
        }
        .environmentObject(viewModel.context)
        
        VStack(spacing: 20.0) {
            FileRoomTimelineView(timelineItem: makeItem(filename: "scanning.pdf",
                                                        fileSize: 3 * 1024 * 1024,
                                                        caption: "The file is being scanned."))
                .environmentObject(scanningViewModel.context)
                .environment(\.timelineContext, scanningViewModel.context)
            
            FileRoomTimelineView(timelineItem: makeItem(filename: "unsafe.pdf",
                                                        fileSize: 3 * 1024 * 1024,
                                                        caption: "The file is not safe."))
                .environmentObject(unsafeViewModel.context)
                .environment(\.timelineContext, unsafeViewModel.context)
        }
        .previewDisplayName("Content Scanner")
    }
    
    static func makeItem(filename: String,
                         fileSize: UInt? = nil,
                         caption: String? = nil,
                         formattedCaption: AttributedString? = nil) -> FileRoomTimelineItem {
        .init(id: .randomEvent,
              timestamp: .mock,
              isOutgoing: false,
              isEditable: false,
              canBeRepliedTo: true,
              sender: .init(id: "Bob"),
              content: .init(filename: filename,
                             caption: caption,
                             formattedCaption: formattedCaption,
                             source: try? MediaSourceProxy(url: .mockMXCFile, mimeType: nil),
                             fileSize: fileSize,
                             thumbnailSource: nil,
                             contentType: nil))
    }
}
