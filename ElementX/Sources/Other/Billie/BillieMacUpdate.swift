//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

/// Billie Chat X for Mac: tells the user when the App Store has a newer version (user's choice: a banner that
/// opens the App Store page; no forced updates). Asks Apple's public lookup service, which only knows App Store
/// releases, so TestFlight builds never trigger it. Checks at launch, on returning to the app, at most every 6 hours.
@Observable
final class BillieMacUpdate {
    static let shared = BillieMacUpdate()
    static let appStoreURL: URL = "https://apps.apple.com/app/id6850001124"
    
    private static let dismissedVersionKey = "billie.macUpdate.dismissedVersion"
    private static let checkInterval: TimeInterval = 6 * 60 * 60
    
    /// The newer App Store version, while it hasn't been dismissed.
    private(set) var availableVersion: String?
    private var lastCheck: Date?
    
    func checkIfDue() {
        guard ProcessInfo.processInfo.isRunningOnMac else { return }
        if let lastCheck, Date.now.timeIntervalSince(lastCheck) < Self.checkInterval { return }
        lastCheck = .now
        Task { await check() }
    }
    
    func dismiss() {
        UserDefaults.standard.set(availableVersion, forKey: Self.dismissedVersionKey)
        availableVersion = nil
    }
    
    private func check() async {
        let current = InfoPlistReader.main.bundleShortVersionString
        guard let storeVersion = await Self.storeVersion() else { return }
        MXLog.info("Mac update check: App Store \(storeVersion), this app \(current)")
        guard Self.isVersion(storeVersion, newerThan: current),
              UserDefaults.standard.string(forKey: Self.dismissedVersionKey) != storeVersion else {
            availableVersion = nil
            return
        }
        availableVersion = storeVersion
    }
    
    private static func storeVersion() async -> String? {
        #if DEBUG
        if let fake = ProcessInfo.processInfo.environment["BILLIE_FAKE_STORE_VERSION"] { return fake }
        #endif
        let bundleID = InfoPlistReader.main.baseBundleIdentifier
        guard let url = URL(string: "https://itunes.apple.com/lookup?bundleId=\(bundleID)&entity=software&t=\(Int(Date.now.timeIntervalSince1970))"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = (json["results"] as? [[String: Any]])?.first else {
            return nil
        }
        return result["version"] as? String
    }
    
    static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let lhs = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let rhs = current.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(lhs.count, rhs.count) {
            let left = index < lhs.count ? lhs[index] : 0
            let right = index < rhs.count ? rhs[index] : 0
            if left != right { return left > right }
        }
        return false
    }
}

/// The "new version" banner at the top of the chat list on the Mac.
struct BillieMacUpdateBanner: View {
    @State private var update = BillieMacUpdate.shared
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    
    var body: some View {
        // A stack, not a Group: an empty Group never appears, so the check would never run.
        VStack(spacing: 0) {
            if let version = update.availableVersion {
                HStack(spacing: 12) {
                    CompoundIcon(\.download, size: .medium, relativeTo: .compound.bodyLG)
                        .foregroundStyle(.compound.iconAccentPrimary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("A new version is available")
                            .font(.compound.bodyMDSemibold)
                            .foregroundStyle(.compound.textPrimary)
                        Text("Billie Chat X \(version)")
                            .font(.compound.bodySM)
                            .foregroundStyle(.compound.textSecondary)
                    }
                    Spacer(minLength: 8)
                    Button("Update") { openURL(BillieMacUpdate.appStoreURL) }
                        .buttonStyle(.compound(.primary, size: .small))
                        .fixedSize()
                    Button { update.dismiss() } label: {
                        CompoundIcon(\.close, size: .small, relativeTo: .compound.bodyMD)
                            .foregroundStyle(.compound.iconSecondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(L10n.actionDismiss)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.compound.bgSubtleSecondary))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
        .onAppear { update.checkIfDue() }
        .onChange(of: scenePhase) { if scenePhase == .active { update.checkIfDue() } }
    }
}
