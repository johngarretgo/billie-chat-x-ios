//
// Copyright 2026 John Go
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// Watches whether the SDK is still writing to its databases, before they're closed for suspension.
///
/// Stopping the sync returns while the last response may still be saved (matrix-rust-sdk#7302). Closing the stores in
/// the middle of that can lose what was in it, so they're only closed once the files stop changing. This only reads
/// the files' dates and sizes, as opening the databases with another copy of SQLite would break the SDK's locks.
nonisolated struct BillieStoreActivity {
    struct FileState: Equatable {
        let modified: Date?
        let size: Int?
    }
    
    /// What a sync response is saved to last: its keys, its position and the state of its rooms.
    ///
    /// Not the event cache, which can stay busy for good: the SDK renews the lock on it 20 times a second for as long as
    /// anything uses it. Closing waits for a write under way there.
    private static let essentialStores = ["matrix-sdk-crypto.sqlite3", "matrix-sdk-state.sqlite3"]
    private static let otherStores = ["matrix-sdk-event-cache.sqlite3", "matrix-sdk-media.sqlite3"]
    
    let directories: [URL]
    
    /// Waits until the essential stores haven't changed for `quietTime`.
    /// - Returns: `false` when they're still changing after `maximumWait`, or when `shouldContinue` said to stop.
    func waitUntilQuiet(quietTime: Duration, maximumWait: Duration, shouldContinue: () -> Bool) async -> Bool {
        let clock = ContinuousClock()
        let start = clock.now
        var state = snapshot(of: Self.essentialStores)
        var lastChange = start
        let othersAtStart = snapshot(of: Self.otherStores)
        
        while shouldContinue() {
            let now = clock.now
            if now - lastChange >= quietTime {
                let others = snapshot(of: Self.otherStores)
                let busy = others.filter { othersAtStart[$0.key] != $0.value }.map(\.key).sorted()
                MXLog.info("The stores are quiet after \(now - start), also written to meanwhile: \(busy)")
                return true
            }
            
            if now - start >= maximumWait {
                MXLog.warning("The stores are still being written to after \(maximumWait).")
                return false
            }
            
            try? await Task.sleep(for: .milliseconds(50))
            
            let newState = snapshot(of: Self.essentialStores)
            if newState != state {
                state = newState
                lastChange = clock.now
            }
        }
        return false
    }
    
    private func snapshot(of stores: [String]) -> [String: FileState] {
        var result = [String: FileState]()
        for directory in directories {
            for store in stores {
                for name in [store, store + "-wal"] {
                    // Not URL.resourceValues, which can return cached values.
                    guard let attributes = try? FileManager.default.attributesOfItem(atPath: directory.appending(path: name).path(percentEncoded: false)) else { continue }
                    result[name] = FileState(modified: attributes[.modificationDate] as? Date, size: attributes[.size] as? Int)
                }
            }
        }
        return result
    }
}
