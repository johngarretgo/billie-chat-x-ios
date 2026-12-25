//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import Synchronization

public nonisolated extension Bundle {
    /// The top-level bundle that contains the entire app.
    static var app: Bundle {
        guard let url = appURL(containing: Bundle.main.bundleURL), let bundle = Bundle(url: url) else {
            return .main
        }
        return bundle
    }
    
    /// The app an extension is in, or nil when the URL isn't an extension's.
    ///
    /// Goes up to the `.app` itself, as the extension is deeper on a Mac:
    /// `MY_APP.app/Contents/PlugIns/MY_APP_EXTENSION.appex` rather than `MY_APP.app/PlugIns/MY_APP_EXTENSION.appex`.
    static func appURL(containing extensionURL: URL) -> URL? {
        guard extensionURL.pathExtension == "appex" else { return nil }
        
        var url = extensionURL
        while url.pathComponents.count > 1 {
            url = url.deletingLastPathComponent()
            if url.pathExtension == "app" { return url }
        }
        return nil
    }
    
    // MARK: - Localisation
    
    /// Overrides `Bundle.app.preferredLocalizations` for testing translations since this is
    /// only for testing, and is changed at runtime only in tests, it's fine to keep as `nonisolated(unsafe)`
    nonisolated(unsafe) static var overrideLocalizations: [String]?
    
    private static let cachedBundles = Mutex<[String: Bundle]>([:])
    
    /// Get an lproj language bundle from the receiver bundle.
    /// - Parameter language: The language to try to load.
    /// - Returns: The lproj bundle if found otherwise nil.
    static func lprojBundle(for language: String) -> Bundle? {
        if let bundle = cachedValue(forKey: language) {
            return bundle
        }
        
        guard let lprojURL = Bundle.app.url(forResource: language, withExtension: "lproj") else {
            return nil
        }
        
        let bundle = Bundle(url: lprojURL)
        
        cacheValue(bundle, forKey: language)
        
        return bundle
    }
    
    // MARK: - Private
    
    private static func cacheValue(_ value: Bundle?, forKey key: String) {
        cachedBundles.withLock { $0[key] = value }
    }
    
    private static func cachedValue(forKey key: String) -> Bundle? {
        cachedBundles.withLock { $0[key] }
    }
}
