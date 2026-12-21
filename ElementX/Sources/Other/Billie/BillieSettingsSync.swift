//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Combine
import SwiftUI

/// Settings sync with Billie Chat (`moe.sable.app.settings`, `{ v: 1, settings: {…} }`).
///
/// Only the settings both apps have are shared: the theme (system, light or dark) and link previews.
/// Like Billie Chat, nothing is synced unless "settings sync" is switched on (`settingsSyncEnabled`).
final class BillieSettingsSync {
    static let shared = BillieSettingsSync()
    static let type = "moe.sable.app.settings"
    private static let version = 1

    private weak var appSettings: AppSettings?
    private var cancellables = Set<AnyCancellable>()
    private var isApplyingRemote = false
    private(set) var isEnabled = false

    func start(appSettings: AppSettings) {
        guard self.appSettings !== appSettings else { return }
        self.appSettings = appSettings
        cancellables.removeAll()

        NotificationCenter.default.publisher(for: .billieAccountConfigured)
            .merge(with: NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification))
            .sink { [weak self] _ in Task { await self?.pull() } }
            .store(in: &cancellables)

        appSettings.appAppearancePublisher
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] _ in Task { await self?.push() } }
            .store(in: &cancellables)

        Task { await pull() }
    }

    /// Applies the shared settings from the account, if sync is on there.
    func pull() async {
        guard let appSettings,
              let object = await BillieAccount.shared.accountDataObject(Self.type),
              object["v"] as? Int == Self.version,
              let settings = object["settings"] as? [String: Any] else {
            return
        }
        isEnabled = settings["settingsSyncEnabled"] as? Bool == true
        guard isEnabled else { return }

        isApplyingRemote = true
        defer { isApplyingRemote = false }

        let appearance = Self.appearance(from: settings)
        if appSettings.appAppearance != appearance {
            appSettings.appAppearance = appearance
        }
        if let urlPreview = settings["urlPreview"] as? Bool {
            appSettings.unencryptedRoomsLinkPreviewsEnabled = urlPreview
        }
    }

    /// Writes the shared settings back, keeping every other Billie Chat setting as it is.
    func push() async {
        guard !isApplyingRemote, let appSettings else { return }
        guard var object = await BillieAccount.shared.accountDataObject(Self.type),
              object["v"] as? Int == Self.version,
              var settings = object["settings"] as? [String: Any],
              settings["settingsSyncEnabled"] as? Bool == true else {
            return
        }
        switch appSettings.appAppearance {
        case .system:
            settings["useSystemTheme"] = true
        case .light:
            settings["useSystemTheme"] = false
            settings["themeId"] = "light-theme"
        case .dark:
            settings["useSystemTheme"] = false
            settings["themeId"] = "dark-theme"
        }
        settings["urlPreview"] = appSettings.unencryptedRoomsLinkPreviewsEnabled
        object["settings"] = settings
        object["synctoken"] = UUID().uuidString
        await BillieAccount.shared.setAccountData(Self.type, object: object)
    }

    static func appearance(from settings: [String: Any]) -> AppAppearance {
        if settings["useSystemTheme"] as? Bool ?? true {
            return .system
        }
        let themeID = (settings["themeId"] as? String ?? "").lowercased()
        return themeID.contains("dark") ? .dark : .light
    }
}
