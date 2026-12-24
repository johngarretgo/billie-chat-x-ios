//
// Copyright 2025 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct SpaceSettingsScreen: View {
    @Bindable var context: RoomDetailsScreenViewModel.Context
    
    var body: some View {
        if ProcessInfo.processInfo.isRunningOnMac {
            macBody
                .navigationTitle(L10n.commonSettings)
                .sheet(item: $context.leaveSpaceViewModel) { viewModel in
                    LeaveSpaceView(context: viewModel.context)
                }
        } else {
            formBody
        }
    }
    
    private var formBody: some View {
        Form {
            editSection
            if context.viewState.canSeeSecurityAndPrivacy {
                securitySection
            }
            peopleSection
            leaveSpaceSection
        }
        .compoundList()
        .navigationTitle(L10n.commonSettings)
        .sheet(item: $context.leaveSpaceViewModel) { viewModel in
            LeaveSpaceView(context: viewModel.context)
        }
    }
    
    // MARK: - Mac (Billie Chat X): a lighter, centred layout (user's request)
    
    private var macBody: some View {
        ScrollView {
            VStack(spacing: 24) {
                macHeader
                macCard {
                    if context.viewState.canSeeSecurityAndPrivacy {
                        macRow(title: L10n.screenSpaceSettingsSecurityAndPrivacy, icon: \.lock, tint: Color(red: 0.2, green: 0.5, blue: 0.95)) {
                            context.send(viewAction: .processTapSecurityAndPrivacy)
                        }
                        Divider().padding(.leading, 60)
                    }
                    macRow(title: L10n.commonPeople, icon: \.user, tint: Color(red: 0.1, green: 0.6, blue: 0.45),
                           detail: context.viewState.hasMemberIdentityVerificationStateViolations ? nil : String(context.viewState.joinedMembersCount),
                           showsWarning: context.viewState.hasMemberIdentityVerificationStateViolations) {
                        context.send(viewAction: .processTapPeople)
                    }
                    if context.viewState.canEditRolesOrPermissions {
                        Divider().padding(.leading, 60)
                        macRow(title: L10n.screenSpaceSettingsRolesAndPermissions, icon: \.admin, tint: Color(red: 0.55, green: 0.35, blue: 0.9)) {
                            context.send(viewAction: .processTapRolesAndPermissions)
                        }
                    }
                }
                macCard {
                    macRow(title: L10n.screenSpaceSettingsLeaveSpace, icon: \.leave, tint: .compound.iconCriticalPrimary,
                           isDestructive: true, showsChevron: false) {
                        context.send(viewAction: .processTapLeave)
                    }
                }
            }
            .frame(maxWidth: 640)
            .padding(.horizontal, 32)
            .padding(.vertical, 28)
            .frame(maxWidth: .infinity)
        }
        .background(Color.compound.bgSubtleSecondaryLevel0.ignoresSafeArea())
    }
    
    private var macHeader: some View {
        VStack(spacing: 10) {
            RoomAvatarImage(avatar: context.viewState.details.avatar,
                            avatarSize: .custom(72),
                            mediaProvider: context.mediaProvider)
                .accessibilityHidden(true)
            VStack(spacing: 3) {
                Text(context.viewState.details.name ?? context.viewState.details.id)
                    .font(.compound.headingSMSemibold)
                    .foregroundStyle(.compound.textPrimary)
                    .lineLimit(1)
                Text([context.viewState.details.canonicalAlias,
                      "\(context.viewState.joinedMembersCount) member\(context.viewState.joinedMembersCount == 1 ? "" : "s")"]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.compound.bodySM)
                    .foregroundStyle(.compound.textSecondary)
                    .lineLimit(1)
            }
            if context.viewState.canEditBaseInfo {
                Button { context.send(viewAction: .processTapEdit) } label: {
                    Label {
                        Text(L10n.actionEdit).font(.compound.bodyMDSemibold)
                    } icon: {
                        CompoundIcon(\.edit, size: .xSmall, relativeTo: .compound.bodyMD)
                    }
                    .labelStyle(.custom(spacing: 6))
                    .foregroundStyle(.compound.textPrimary)
                    .padding(.horizontal, 16)
                    .frame(height: 32)
                    .background(Capsule().fill(Color.compound.bgCanvasDefault))
                    .overlay(Capsule().stroke(Color.compound.borderInteractiveSecondary, lineWidth: 1))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
                .accessibilityIdentifier(A11yIdentifiers.spaceSettingsScreen.editBaseInfo)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }
    
    private func macCard(@ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0, content: content)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.compound.bgCanvasDefault))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.compound.borderInteractiveSecondary.opacity(0.5), lineWidth: 1))
    }
    
    private func macRow(title: String, icon: KeyPath<CompoundIcons, Image>, tint: Color, detail: String? = nil,
                        showsWarning: Bool = false, isDestructive: Bool = false, showsChevron: Bool = true,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                CompoundIcon(icon, size: .small, relativeTo: .compound.bodyMD)
                    .foregroundStyle(tint)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 8).fill(tint.opacity(0.12)))
                Text(title)
                    .font(.compound.bodyLG)
                    .foregroundStyle(isDestructive ? Color.compound.textCriticalPrimary : .compound.textPrimary)
                Spacer()
                if showsWarning {
                    CompoundIcon(\.infoSolid, size: .small, relativeTo: .compound.bodyMD)
                        .foregroundStyle(.compound.iconCriticalPrimary)
                }
                if let detail {
                    Text(detail)
                        .font(.compound.bodyMD)
                        .foregroundStyle(.compound.textSecondary)
                }
                if showsChevron {
                    CompoundIcon(\.chevronRight, size: .small, relativeTo: .compound.bodyMD)
                        .foregroundStyle(.compound.iconTertiary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(BillieHoverButtonStyle())
    }
    
    private var editSection: some View {
        Section {
            ListRow(kind: .custom { editRow })
                .accessibilityIdentifier(A11yIdentifiers.spaceSettingsScreen.editBaseInfo)
        }
    }
    
    @ViewBuilder
    private var editRow: some View {
        if context.viewState.canEditBaseInfo {
            Button {
                context.send(viewAction: .processTapEdit)
            } label: {
                editRowContent
            }
        } else {
            editRowContent
        }
    }
    
    private var editRowContent: some View {
        HStack(spacing: 12) {
            RoomAvatarImage(avatar: context.viewState.details.avatar,
                            avatarSize: .room(on: .spaceSettings),
                            mediaProvider: context.mediaProvider)
                .accessibilityHidden(true)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(context.viewState.details.name ?? context.viewState.details.id)
                    .lineLimit(1)
                    .font(.compound.headingMD)
                    .foregroundStyle(.compound.textPrimary)
                if let alias = context.viewState.details.canonicalAlias {
                    Text(alias)
                        .lineLimit(1)
                        .font(.compound.bodySM)
                        .foregroundStyle(.compound.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            
            if context.viewState.canEditBaseInfo {
                ListRowAccessory.navigationLink
            }
        }
        .padding(.horizontal, ListRowPadding.horizontal)
        .padding(.vertical, 16)
    }
    
    private var securitySection: some View {
        Section {
            ListRow(label: .default(title: L10n.screenSpaceSettingsSecurityAndPrivacy, icon: \.lock),
                    kind: .navigationLink {
                        context.send(viewAction: .processTapSecurityAndPrivacy)
                    })
        }
    }
    
    private var peopleSection: some View {
        Section {
            if context.viewState.hasMemberIdentityVerificationStateViolations {
                ListRow(label: .default(title: L10n.commonPeople, icon: \.user),
                        details: .icon(CompoundIcon(\.infoSolid).foregroundStyle(.compound.iconCriticalPrimary)),
                        kind: .navigationLink {
                            context.send(viewAction: .processTapPeople)
                        })
            } else {
                ListRow(label: .default(title: L10n.commonPeople, icon: \.user),
                        details: .title(String(context.viewState.joinedMembersCount)),
                        kind: .navigationLink {
                            context.send(viewAction: .processTapPeople)
                        })
            }
            
            if context.viewState.canEditRolesOrPermissions {
                ListRow(label: .default(title: L10n.screenSpaceSettingsRolesAndPermissions, icon: \.admin),
                        kind: .navigationLink {
                            context.send(viewAction: .processTapRolesAndPermissions)
                        })
            }
        }
    }
    
    private var leaveSpaceSection: some View {
        ListRow(label: .action(title: L10n.screenSpaceSettingsLeaveSpace,
                               icon: \.leave,
                               role: .destructive),
                kind: .button { context.send(viewAction: .processTapLeave) })
    }
}

// MARK: - Previews

struct SpaceSettingsScreen_Previews: PreviewProvider, TestablePreview {
    static let ownerViewModel = makeViewModel(members: .allMembersAsCreator)
    
    static let userViewModel = makeViewModel(members: .allMembers)
    
    static func makeViewModel(members: [RoomMemberProxyMock]) -> RoomDetailsScreenViewModel {
        RoomDetailsScreenViewModel(roomProxy: JoinedRoomProxyMock(.init(name: "Space",
                                                                        avatarURL: .mockMXCAvatar,
                                                                        isSpace: true,
                                                                        canonicalAlias: "#space:matrix.org",
                                                                        members: members)),
                                   userSession: UserSessionMock(.init()),
                                   analyticsService: AnalyticsServiceMock(.init()),
                                   userIndicatorController: UserIndicatorControllerMock(),
                                   notificationSettingsProxy: NotificationSettingsProxyMock(with: NotificationSettingsProxyMockConfiguration()),
                                   attributedStringBuilder: AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock))
    }
    
    static var previews: some View {
        ElementNavigationStack {
            SpaceSettingsScreen(context: ownerViewModel.context)
        }
        .previewDisplayName("Owner")
        
        ElementNavigationStack {
            SpaceSettingsScreen(context: userViewModel.context)
        }
        .previewDisplayName("User")
    }
}
