//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation
@preconcurrency import MatrixRustSDK
import os
import UIKit

actor MediaLoader: MediaLoaderProtocol {
    // We noticed that the keyboard appears to hold onto a reference to the `Context` of the last
    // screen that had text input focus, resulting in its MediaProvider staying alive which in
    // turn keeps this loader alive: https://github.com/element-hq/element-x-ios/issues/4465
    // Therefore the client is `weak` so that the underlying `MatrixRustSDK.Client` is released
    // when e.g. clearing the cache, otherwise we have the potential for 2 `Client`s to be alive
    // at the same time causing havoc.
    //
    // Whilst a more correct fix would be to make `Context.mediaProvider` weak, this requires a
    // bunch of workarounds in our preview tests to keep the mock provider alive as some ViewModels
    // don't have an accompanying ClientMock to own it.
    private weak var client: ClientProtocol?
    private var ongoingRequests = [MediaSourceProxy: Task<Data, Error>]()
    
    init(client: ClientProtocol) {
        self.client = client
    }
    
    func loadMediaContentForSource(_ source: MediaSourceProxy) async throws -> Data {
        try await enqueueLoadMediaRequest(forSource: source) { [weak client] in
            guard let client else { throw MediaLoaderError.missingClient }
            return try await client.getMediaContent(mediaSource: source.underlyingSource, progressWatcher: nil)
        }
    }
    
    func loadMediaThumbnailForSource(_ source: MediaSourceProxy, width: UInt, height: UInt) async throws -> Data {
        try await enqueueLoadMediaRequest(forSource: source) { [weak client] in
            guard let client else { throw MediaLoaderError.missingClient }
            return try await client.getMediaThumbnail(mediaSource: source.underlyingSource, width: UInt64(width), height: UInt64(height), animated: false)
        }
    }
    
    func loadCachedMediaThumbnailForSource(_ source: MediaSourceProxy, width: UInt, height: UInt) async throws -> Data? {
        try await BillieMediaGate.shared.run { [weak client] in
            guard let client else { throw MediaLoaderError.missingClient }
            return try await client.getCachedMediaThumbnail(mediaSource: source.underlyingSource, width: UInt64(width), height: UInt64(height), animated: false)
        }
    }
    
    func loadMediaFileForSource(_ source: MediaSourceProxy, filename: String?) async throws -> MediaFileHandleProxy {
        let result = try await BillieMediaGate.shared.run { [weak client] in
            guard let client else { throw MediaLoaderError.missingClient }
            return try await client.getMediaFile(mediaSource: source.underlyingSource,
                                                 filename: filename,
                                                 mimeType: source.mimeType ?? "application/octet-stream",
                                                 useCache: true,
                                                 tempDir: nil,
                                                 progressWatcher: nil)
        }
        
        return MediaFileHandleProxy(handle: result)
    }
    
    // MARK: - Private
    
    private func enqueueLoadMediaRequest(forSource source: MediaSourceProxy, operation: @escaping @Sendable () async throws -> Data) async throws -> Data {
        if let ongoingRequest = ongoingRequests[source] {
            return try await ongoingRequest.value
        }
        
        // Wrap the SDK call in a Task so `ongoingRequests` is only mutated when resuming from
        // `task.value` (a runtime-managed await that hops back onto the actor) rather than when
        // resuming directly from the SDK's continuation, which can fire on a Rust thread and
        // mutate the dictionary off-actor, corrupting its storage.
        let ongoingRequest = Task { try await BillieMediaGate.shared.run(operation) }
        ongoingRequests[source] = ongoingRequest
        
        defer {
            ongoingRequests[source] = nil
        }
        
        return try await ongoingRequest.value
    }
}

/// Billie Chat X: holds media requests back while the app is about to be suspended.
///
/// Every media request locks the media store in the App Group, even when the file is already cached. iOS kills an app
/// that is suspended holding such a lock (0xdead10cc, seen on build 54), and pausing the sync doesn't stop media requests.
/// Only the app closes the gate, so it's always open in the extensions.
nonisolated final class BillieMediaGate: Sendable {
    static let shared = BillieMediaGate()
    
    private struct State {
        var isOpen = true
        var waiters = [CheckedContinuation<Void, Never>]()
        /// Cancels each request that is under way.
        var running = [UUID: @Sendable () -> Void]()
        var interrupted = Set<UUID>()
    }
    
    private let state = OSAllocatedUnfairLock(initialState: State())
    
    var isOpen: Bool {
        state.withLock { $0.isOpen }
    }
    
    /// Runs the request once the gate is open. A request interrupted by `finishRunning` starts again after the gate reopens.
    func run<T: Sendable>(_ operation: @escaping @Sendable () async throws -> T) async throws -> T {
        while true {
            await waitUntilOpen()
            try Task.checkCancellation()
            
            let id = UUID()
            let task: Task<T, Error>? = state.withLock { state in
                guard state.isOpen else { return nil }
                let task = Task { try await operation() }
                state.running[id] = { task.cancel() }
                return task
            }
            guard let task else { continue }
            
            let result = await withTaskCancellationHandler { await task.result } onCancel: { task.cancel() }
            let wasInterrupted = state.withLock { state in
                state.running[id] = nil
                return state.interrupted.remove(id) != nil
            }
            
            if case .failure = result, wasInterrupted { continue }
            return try result.get()
        }
    }
    
    func close() {
        state.withLock { $0.isOpen = false }
    }
    
    func open() {
        let waiters = state.withLock { state in
            state.isOpen = true
            defer { state.waiters = [] }
            return state.waiters
        }
        waiters.forEach { $0.resume() }
    }
    
    /// Waits for the requests under way, then interrupts whatever is left. Stops early if the gate reopens.
    func finishRunning(timeout: Duration) async {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            guard state.withLock({ !$0.isOpen && !$0.running.isEmpty }) else { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
        
        let cancellations = state.withLock { state in
            guard !state.isOpen else { return [@Sendable () -> Void]() }
            state.interrupted.formUnion(state.running.keys)
            return Array(state.running.values)
        }
        cancellations.forEach { $0() }
    }
    
    private func waitUntilOpen() async {
        await withCheckedContinuation { continuation in
            let isOpen = state.withLock { state in
                if !state.isOpen { state.waiters.append(continuation) }
                return state.isOpen
            }
            if isOpen { continuation.resume() }
        }
    }
}
