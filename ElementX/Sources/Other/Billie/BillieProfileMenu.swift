//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

/// What the profile menu asks the app to open.
enum BillieProfileAction: String {
    case editProfile, linkNewDevice, settings, logOut
    
    static let notification = Notification.Name("billieProfileAction")
    
    func post() {
        NotificationCenter.default.post(name: Self.notification, object: rawValue)
    }
    
    init?(_ notification: Notification) {
        guard let rawValue = notification.object as? String else { return nil }
        self.init(rawValue: rawValue)
    }
}

/// Billie Chat X for Mac: the profile picture's menu, like Billie Chat's: status message, presence, profile, linking a
/// device, settings and signing out.
struct BillieProfileMenu: View {
    let profile: UserProfile
    let onAction: (BillieProfileAction) -> Void
    
    @State private var rail = BillieMacRail.shared
    @Environment(\.colorScheme) private var colorScheme
    
    private let bannerHeight: CGFloat = 88
    private let avatarSize: CGFloat = 72
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            VStack(spacing: 12) {
                if rail.sharesPresence {
                    presencePicker
                } else {
                    Text("Your status is hidden from others. To pick one, turn on “\(L10n.screenAdvancedSettingsSharePresence)” in Settings.")
                        .font(.compound.bodySM)
                        .foregroundStyle(.compound.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                card {
                    row("Edit profile", icon: \.edit, action: .editProfile)
                    if rail.canLinkNewDevice {
                        row(L10n.commonLinkNewDevice, icon: \.qrCode, action: .linkNewDevice)
                    }
                    row(L10n.commonSettings, icon: \.settings, action: .settings)
                }
                card {
                    row("Log out", icon: \.signOut, action: .logOut)
                }
            }
            .padding(.horizontal, 12)
        }
        .padding(.bottom, 12)
        .frame(width: 320)
        .background(Color.compound.bgCanvasDefault.ignoresSafeArea())
        .presentationCompactAdaptation(.popover)
        .task { await BillieStatusMessage.shared.load() }
    }
    
    // MARK: - Header
    
    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .top) {
                banner
                HStack(alignment: .bottom, spacing: 10) {
                    avatar(size: avatarSize)
                        .padding(4)
                        .background(Circle().fill(Color.compound.bgCanvasDefault))
                        .overlay(alignment: .bottomTrailing) {
                            BilliePresenceDot(presence: rail.shownPresence, size: 14)
                                .padding(3)
                                .background(Circle().fill(Color.compound.bgCanvasDefault))
                        }
                    if rail.sharesPresence {
                        BillieStatusMessageField()
                            .padding(.bottom, 2)
                    } else {
                        Spacer(minLength: 0)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, bannerHeight - avatarSize * 0.55)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(profile.displayName ?? profile.id)
                    .font(.compound.headingSMSemibold)
                    .foregroundStyle(.compound.textPrimary)
                Text(profile.id)
                    .font(.compound.bodySM)
                    .foregroundStyle(.compound.textSecondary)
                    .textSelection(.enabled)
            }
            .lineLimit(1)
            .padding(.horizontal, 16)
        }
    }
    
    /// The profile picture, blurred, as Billie Chat shows without a banner of your own.
    private var banner: some View {
        Color.compound.bgSubtlePrimary
            .overlay {
                avatar(size: 360)
                    .blur(radius: 28)
            }
            .overlay(Color.black.opacity(0.12))
            .frame(height: bannerHeight)
            .clipped()
            .accessibilityHidden(true)
    }
    
    private func avatar(size: CGFloat) -> some View {
        LoadableAvatarImage(url: profile.avatarURL,
                            name: profile.displayName,
                            contentID: profile.id,
                            avatarSize: .custom(size),
                            mediaProvider: rail.mediaProvider)
    }
    
    // MARK: - Presence
    
    private var presencePicker: some View {
        HStack(spacing: 0) {
            ForEach(BilliePresence.allCases, id: \.self) { option in
                let isSelected = option == rail.presence
                Button { rail.setPresence?(option) } label: {
                    HStack(spacing: 6) {
                        BilliePresenceDot(presence: option, size: 9)
                        Text(option.title)
                            .font(isSelected ? .compound.bodySMSemibold : .compound.bodySM)
                            .foregroundStyle(.compound.textPrimary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 9)
                                .fill(colorScheme == .dark ? Color.compound.bgSubtlePrimary : .compound.bgCanvasDefault)
                                .shadow(color: .black.opacity(0.14), radius: 2, y: 1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.compound.bgSubtleSecondary))
    }
    
    // MARK: - Rows
    
    private func card(@ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0, content: content)
            .padding(4)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.compound.bgSubtleSecondary))
    }
    
    private func row(_ title: String, icon: KeyPath<CompoundIcons, Image>, action: BillieProfileAction) -> some View {
        Button { onAction(action) } label: {
            HStack(spacing: 10) {
                CompoundIcon(icon, size: .small, relativeTo: .compound.bodyMD)
                    .foregroundStyle(.compound.iconPrimary)
                Text(title)
                    .font(.compound.bodyMD)
                    .foregroundStyle(.compound.textPrimary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 38)
            .contentShape(Rectangle())
        }
        .buttonStyle(BillieCardRowStyle())
    }
}

/// Darkens on hover, for rows that already sit on a grey card.
private struct BillieCardRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration)
    }
    
    private struct Row: View {
        let configuration: ButtonStyle.Configuration
        @State private var isHovered = false
        
        var body: some View {
            configuration.label
                .background(RoundedRectangle(cornerRadius: 9)
                    .fill(isHovered || configuration.isPressed ? Color.compound.bgSubtlePrimary : .clear))
                .onHover { isHovered = $0 }
        }
    }
}

/// "What's on your mind?": Return or the tick saves, × removes the message.
private struct BillieStatusMessageField: View {
    @State private var status = BillieStatusMessage.shared
    @State private var draft = BillieStatusMessage.shared.text
    @State private var isSaving = false
    @State private var hasFailed = false
    @Environment(\.colorScheme) private var colorScheme
    
    private var hasChanges: Bool { draft.trimmingCharacters(in: .whitespacesAndNewlines) != status.text }
    
    var body: some View {
        HStack(spacing: 6) {
            TextField("What’s on your mind?", text: $draft)
                .textFieldStyle(.plain)
                .font(.compound.bodySM)
                .foregroundStyle(.compound.textPrimary)
                .submitLabel(.done)
                .onSubmit { save(draft) }
                .disabled(isSaving)
            if isSaving {
                ProgressView().controlSize(.mini)
            } else if hasChanges {
                button(\.check, label: L10n.actionSave) { save(draft) }
            } else if !status.text.isEmpty {
                button(\.close, label: "Clear status message") { save("") }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 12)
            .fill(colorScheme == .dark ? Color.compound.bgSubtlePrimary : .compound.bgCanvasDefault)
            .shadow(color: .black.opacity(0.16), radius: 3, y: 1))
        .overlay {
            if hasFailed {
                RoundedRectangle(cornerRadius: 12).stroke(Color.compound.borderCriticalPrimary, lineWidth: 1)
            }
        }
        .help(hasFailed ? "Couldn’t save your status message. Try again." : "")
        .onChange(of: status.text) { oldValue, newValue in
            // Loaded, or changed in another app; keep what's being typed.
            if draft == oldValue { draft = newValue }
        }
    }
    
    private func button(_ icon: KeyPath<CompoundIcons, Image>, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            CompoundIcon(icon, size: .xSmall, relativeTo: .compound.bodySM)
                .foregroundStyle(.compound.iconSecondary)
                .padding(4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }
    
    private func save(_ text: String) {
        guard !isSaving else { return }
        isSaving = true
        Task {
            hasFailed = await !status.save(text)
            if !hasFailed { draft = status.text }
            isSaving = false
        }
    }
}
