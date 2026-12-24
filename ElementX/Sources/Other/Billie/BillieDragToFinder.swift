//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import SwiftUI
import Synchronization
import UniformTypeIdentifiers

extension View {
    /// Billie Chat X for Mac: lets a file, picture or video in a message be dragged out to Finder or another app.
    /// The file is downloaded (and decrypted) when it's dropped, under its own name.
    @ViewBuilder
    func billieDragToFinder(source: MediaSourceProxy?, filename: String, mediaProvider: MediaProviderProtocol?) -> some View {
        if ProcessInfo.processInfo.isRunningOnMac, let source, let mediaProvider {
            onDrag {
                BillieDragToFinder.itemProvider(source: source, filename: filename, mediaProvider: mediaProvider)
            }
        } else {
            self
        }
    }
}

nonisolated enum BillieDragToFinder {
    static func itemProvider(source: MediaSourceProxy, filename: String, mediaProvider: MediaProviderProtocol) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.suggestedName = filename
        let type = UTType(filenameExtension: (filename as NSString).pathExtension) ?? .data
        provider.registerFileRepresentation(for: type, visibility: .all) { completion in
            // The handler runs on a background queue: wait there for the download, then answer.
            let done = DispatchSemaphore(value: 0)
            let fileURL = Mutex<URL?>(nil)
            Task {
                let url = await namedCopy(source: source, filename: filename, mediaProvider: mediaProvider)
                fileURL.withLock { $0 = url }
                done.signal()
            }
            done.wait()
            if let url = fileURL.withLock({ $0 }) {
                completion(url, false, nil)
            } else {
                completion(nil, false, MediaProviderError.failedRetrievingFile)
            }
            return nil
        }
        return provider
    }
    
    /// Downloads the attachment and returns a copy named after it (the cached copy may carry another name).
    private static func namedCopy(source: MediaSourceProxy, filename: String, mediaProvider: MediaProviderProtocol) async -> URL? {
        guard case .success(let handle) = await mediaProvider.loadFileFromSource(source, filename: filename),
              let url = handle.url else {
            MXLog.error("Drag to Finder: the file could not be loaded.")
            return nil
        }
        do {
            let folder = URL.temporaryDirectory.appending(path: "billie-drag/\(UUID().uuidString)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let named = folder.appending(path: filename.isEmpty ? url.lastPathComponent : filename)
            try FileManager.default.copyItem(at: url, to: named)
            return named
        } catch {
            return url
        }
    }
}
