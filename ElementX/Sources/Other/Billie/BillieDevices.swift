//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

/// The account's devices, for the Mac settings window's Manage account page.
@Observable
final class BillieDevicesModel {
    struct Device: Identifiable, Equatable {
        let id: String
        var name: String?
        var lastSeen: Date?
        var ipAddress: String?
        var key: String?
        /// Nil when it can't be told.
        var isVerified: Bool?
        
        var isMobile: Bool {
            (name ?? "").range(of: "iphone|ipad|android|mobile|ios|phone", options: [.regularExpression, .caseInsensitive]) != nil
        }
    }
    
    /// Nil until loaded.
    var devices: [Device]?
    var hasFailed = false
    
    init(devices: [Device]? = nil) {
        self.devices = devices
    }
    
    func load() async {
        let account = BillieAccount.shared
        guard let userID = account.userID,
              let result = await account.clientAPI("GET", "/_matrix/client/v3/devices"), result.status == 200,
              let list = result.json?["devices"] as? [[String: Any]] else {
            hasFailed = devices == nil
            return
        }
        hasFailed = false
        var loaded: [Device] = list.compactMap { item in
            guard let id = item["device_id"] as? String else { return nil }
            let lastSeen = (item["last_seen_ts"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
            // Keep what the last load found out, so refreshing doesn't make it blink.
            let known = devices?.first { $0.id == id }
            return Device(id: id, name: item["display_name"] as? String, lastSeen: lastSeen, ipAddress: item["last_seen_ip"] as? String,
                          key: known?.key, isVerified: known?.isVerified)
        }
        loaded.sort { ($0.lastSeen ?? .distantPast) > ($1.lastSeen ?? .distantPast) }
        devices = loaded
        
        guard let keys = await account.clientAPI("POST", "/_matrix/client/v3/keys/query", body: ["device_keys": [userID: [String]()]]),
              keys.status == 200, let response = keys.json else { return }
        let ownKeys = (response["device_keys"] as? [String: Any])?[userID] as? [String: Any] ?? [:]
        let masterKey = await account.masterKeyProvider?()
        let verified = masterKey.flatMap { BillieDeviceTrust.verifiedDeviceIDs(response: response, userID: userID, masterKey: $0) }
        for index in loaded.indices {
            let id = loaded[index].id
            loaded[index].key = ((ownKeys[id] as? [String: Any])?["keys"] as? [String: String])?["ed25519:\(id)"]
            loaded[index].isVerified = verified.map { $0.contains(id) }
        }
        devices = loaded
    }
    
    func rename(_ device: Device, to name: String) async -> Bool {
        let path = "/_matrix/client/v3/devices/\(BillieAccount.encode(device.id))"
        guard await BillieAccount.shared.clientAPI("PUT", path, body: ["display_name": name])?.status == 200 else { return false }
        if let index = devices?.firstIndex(where: { $0.id == device.id }) { devices?[index].name = name }
        return true
    }
}

/// Billie Chat X for Mac: every signed-in device as a card, like Billie Chat for Mac's Devices page.
struct BillieDevicesScreen: View {
    let ownDeviceID: String?
    var onLinkNewDevice: (() -> Void)?
    let onRemoveThisDevice: () -> Void
    /// Opens a page of the server's account site.
    let onOpenPage: (URL) -> Void
    
    @State var model = BillieDevicesModel()
    @State private var hasNoAccountPage = false
    
    private var ownDevice: BillieDevicesModel.Device? {
        model.devices?.first { $0.id == ownDeviceID }
    }
    
    private var otherDevices: [BillieDevicesModel.Device] {
        model.devices?.filter { $0.id != ownDeviceID } ?? []
    }
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if model.hasFailed {
                    VStack(spacing: 12) {
                        Text("Your devices couldn't be loaded.")
                            .font(.compound.bodyMD)
                            .foregroundStyle(.compound.textSecondary)
                        Button(L10n.actionTryAgain) { Task { await model.load() } }
                            .buttonStyle(.compound(.secondary, size: .small))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                } else if model.devices == nil {
                    ProgressView()
                        .controlSize(.large)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                } else {
                    content
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(Color.compound.bgCanvasDefault)
        .navigationTitle("Devices")
        .task { await model.load() }
        // Devices are removed on the server's page, so look again on coming back.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            Task { await model.load() }
        }
        .alert("Your server has no page for this", isPresented: $hasNoAccountPage) { }
    }
    
    @ViewBuilder
    private var content: some View {
        if let ownDevice {
            section("This device") {
                BillieDeviceCard(device: ownDevice, isCurrent: true, onRename: rename, onRemove: onRemoveThisDevice)
            }
        }
        if let onLinkNewDevice {
            Button(action: onLinkNewDevice) {
                HStack(spacing: 8) {
                    CompoundIcon(\.qrCode, size: .small, relativeTo: .compound.bodyMD)
                    Text(L10n.commonLinkNewDevice).font(.compound.bodyMDSemibold)
                }
                .foregroundStyle(.compound.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(Capsule().fill(Color.compound.bgSubtleSecondary))
                .overlay(Capsule().strokeBorder(Color.compound.borderInteractiveSecondary))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        if !otherDevices.isEmpty {
            section("Other devices") {
                accountPageCard
                ForEach(otherDevices) { device in
                    BillieDeviceCard(device: device, isCurrent: false, onRename: rename) { openAccountPage(removing: device.id) }
                }
            }
        }
    }
    
    private var accountPageCard: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Your account page")
                    .font(.compound.bodyMD)
                    .foregroundStyle(.compound.textPrimary)
                Text("Removing a device opens your server's account page, where you confirm it.")
                    .font(.compound.bodySM)
                    .foregroundStyle(.compound.textSecondary)
            }
            Spacer(minLength: 0)
            Button("Open") { openAccountPage(removing: nil) }
                .buttonStyle(.compound(.secondary, size: .small))
                .fixedSize()
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.compound.bgSubtleSecondary))
    }
    
    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.compound.bodySMSemibold)
                .foregroundStyle(.compound.textSecondary)
            content()
        }
    }
    
    private func rename(_ device: BillieDevicesModel.Device, name: String) async -> Bool {
        await model.rename(device, to: name)
    }
    
    private func openAccountPage(removing deviceID: String?) {
        Task {
            if let url = await BillieAccount.shared.accountPageProvider?(deviceID) {
                onOpenPage(url)
            } else {
                hasNoAccountPage = true
            }
        }
    }
}

private struct BillieDeviceCard: View {
    let device: BillieDevicesModel.Device
    let isCurrent: Bool
    let onRename: (BillieDevicesModel.Device, String) async -> Bool
    let onRemove: () -> Void
    
    @State private var isShowingDetails = false
    @State private var isRenaming = false
    @State private var isSaving = false
    @State private var hasRenameFailed = false
    @State private var newName = ""
    @FocusState private var isNameFocused: Bool
    
    private var subtitle: String? {
        let status = device.isVerified.map { $0 ? "verified" : "not verified" }
        if isCurrent { return ["This device", status].compactMap(\.self).joined(separator: " · ") }
        return status.map { $0.prefix(1).uppercased() + $0.dropFirst() }
    }
    
    private var lastActive: String {
        guard let date = device.lastSeen else { return "Unknown" }
        let time = date.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(date) { return "Today \(time)" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday \(time)" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if isRenaming { renameField }
            HStack(alignment: .top, spacing: 16) {
                fact("Last active", isCurrent ? "Active now" : lastActive, color: isCurrent ? .compound.textSuccessPrimary : .compound.textPrimary)
                fact("Device ID", device.id)
            }
            details
            removeButton
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.compound.bgCanvasDefault))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(isCurrent ? Color.compound.textPrimary : .compound.borderInteractiveSecondary, lineWidth: isCurrent ? 2 : 1)
        }
    }
    
    private var header: some View {
        HStack(spacing: 12) {
            CompoundIcon(device.isMobile ? \.mobile : \.computer, size: .medium, relativeTo: .compound.bodyLG)
                .foregroundStyle(.compound.iconPrimary)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.compound.bgSubtleSecondary))
            VStack(alignment: .leading, spacing: 1) {
                Text(device.name ?? device.id)
                    .font(.compound.bodyLGSemibold)
                    .foregroundStyle(.compound.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(.compound.bodySM)
                        .foregroundStyle(.compound.textSecondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if !isRenaming {
                Button {
                    newName = device.name ?? ""
                    hasRenameFailed = false
                    isRenaming = true
                    isNameFocused = true
                } label: {
                    Text("Rename")
                        .font(.compound.bodySMSemibold)
                        .foregroundStyle(.compound.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.compound.bgSubtleSecondary))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
    
    private var renameField: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("Device name", text: $newName)
                    .textFieldStyle(.plain)
                    .font(.compound.bodyMD)
                    .focused($isNameFocused)
                    .onSubmit(save)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.compound.bgSubtleSecondary))
                Button(L10n.actionSave, action: save)
                    .buttonStyle(.compound(.primary, size: .small))
                    .disabled(isSaving || newName.trimmingCharacters(in: .whitespaces).isEmpty)
                Button(L10n.actionCancel) { isRenaming = false }
                    .buttonStyle(.compound(.secondary, size: .small))
                    .disabled(isSaving)
            }
            .fixedSize(horizontal: false, vertical: true)
            Text(hasRenameFailed ? "The name couldn't be saved. Try again." : "People you chat with may see this name.")
                .font(.compound.bodySM)
                .foregroundStyle(hasRenameFailed ? Color.compound.textCriticalPrimary : .compound.textSecondary)
        }
    }
    
    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { isShowingDetails.toggle() } label: {
                HStack(spacing: 6) {
                    CompoundIcon(isShowingDetails ? \.chevronDown : \.chevronRight, size: .small, relativeTo: .compound.bodySM)
                    Text(isShowingDetails ? "Hide details" : "More details").font(.compound.bodySM)
                }
                .foregroundStyle(.compound.textSecondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isShowingDetails {
                fact("IP address", device.ipAddress ?? "Unknown")
                fact("Device key", device.key ?? "Unknown")
            }
        }
    }
    
    private var removeButton: some View {
        Button(action: onRemove) {
            HStack(spacing: 8) {
                CompoundIcon(\.delete, size: .small, relativeTo: .compound.bodyMD)
                Text("Remove device").font(.compound.bodyMDSemibold)
            }
            .foregroundStyle(.compound.textCriticalPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .overlay(Capsule().strokeBorder(Color.compound.borderCriticalSubtle))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
    
    private func fact(_ title: String, _ value: String, color: Color = .compound.textPrimary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.compound.bodySM)
                .foregroundStyle(.compound.textSecondary)
            // Zero-width spaces let a long ID wrap anywhere; otherwise it gets a hyphen that isn't part of it.
            Text(value.contains(" ") ? value : value.map(String.init).joined(separator: "\u{200B}"))
                .font(.compound.bodyMD)
                .foregroundStyle(color)
                .accessibilityLabel(value)
                .contextMenu {
                    Button { UIPasteboard.general.string = value } label: { Label(L10n.actionCopy, icon: \.copy) }
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    
    private func save() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !isSaving else { return }
        isSaving = true
        Task {
            let isSaved = await onRename(device, name)
            isSaving = false
            hasRenameFailed = !isSaved
            if isSaved { isRenaming = false }
        }
    }
}
