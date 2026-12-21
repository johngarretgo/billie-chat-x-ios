//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// The From, In, Has, Mentions and Date chips under the search field. Each opens a sheet.
struct SearchScreenFilterBar: View {
    @Bindable var context: SearchScreenViewModel.Context
    @State private var presentedFilter: SearchScreenFilterKind?

    private var filters: SearchScreenFilters {
        context.viewState.filters
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SearchScreenFilterKind.allCases) { kind in
                    chip(for: kind)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .sheet(item: $presentedFilter) { kind in
            SearchScreenFilterSheet(kind: kind, context: context)
                .presentationDetents(kind == .has ? [.medium] : [.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    private func chip(for kind: SearchScreenFilterKind) -> some View {
        let label = activeLabel(for: kind)
        let isActive = label != nil
        return HStack(spacing: 4) {
            Text(label ?? kind.title)
                .font(.compound.bodySMSemibold)
                .lineLimit(1)
            if isActive {
                Button {
                    var updated = filters
                    kind.clear(&updated)
                    context.send(viewAction: .updateFilters(updated))
                } label: {
                    CompoundIcon(\.close, size: .xSmall, relativeTo: .compound.bodySMSemibold)
                }
                .accessibilityLabel("Remove \(kind.title) filter")
            } else {
                CompoundIcon(\.chevronDown, size: .xSmall, relativeTo: .compound.bodySMSemibold)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .foregroundStyle(isActive ? Color.compound.textOnSolidPrimary : Color.compound.textPrimary)
        .background(isActive ? Color.billieBlue : Color.compound.bgCanvasDefault, in: Capsule())
        .overlay(Capsule().stroke(isActive ? Color.clear : Color.compound.borderInteractiveSecondary, lineWidth: 1))
        .contentShape(Capsule())
        .onTapGesture { presentedFilter = kind }
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private func activeLabel(for kind: SearchScreenFilterKind) -> String? {
        switch kind {
        case .from:
            guard !filters.senders.isEmpty else { return nil }
            return "From: " + SearchScreenFilterLabels.firstNames(filters.senders.map(personName))
        case .in:
            guard !filters.roomIDs.isEmpty else { return nil }
            let names = filters.roomIDs.map { id in context.viewState.filterRooms.first { $0.id == id }?.title ?? id }
            return "In: " + (names.count > 2 ? "\(names.count) chats" : names.joined(separator: ", "))
        case .has:
            guard !filters.has.isEmpty else { return nil }
            return "Has: " + filters.has.map { $0.title.lowercased() }.joined(separator: ", ")
        case .mentions:
            guard !filters.mentions.isEmpty else { return nil }
            return "Mentions: " + SearchScreenFilterLabels.firstNames(filters.mentions.map(personName))
        case .date:
            guard !filters.dates.isEmpty else { return nil }
            return SearchScreenFilterLabels.dates(filters.dates)
        }
    }

    private func personName(_ userID: String) -> String {
        context.viewState.filterPeople.first { $0.id == userID }?.displayName
            ?? SearchScreenFilterSheet.knownNames[userID]
            ?? userID
    }
}

enum SearchScreenFilterKind: String, CaseIterable, Identifiable {
    case from, `in`, has, mentions, date

    var id: Self {
        self
    }

    var title: String {
        switch self {
        case .from: "From"
        case .in: "In"
        case .has: "Has"
        case .mentions: "Mentions"
        case .date: "Date"
        }
    }

    func clear(_ filters: inout SearchScreenFilters) {
        switch self {
        case .from: filters.senders = []
        case .in: filters.roomIDs = []
        case .has: filters.has = []
        case .mentions: filters.mentions = []
        case .date: filters.dates = []
        }
    }
}

/// One filter's choices, applied when the user taps Done.
struct SearchScreenFilterSheet: View {
    /// Names of people picked from a directory search, so chips can still name them after the list changes.
    static var knownNames = [String: String]()

    let kind: SearchScreenFilterKind
    @Bindable var context: SearchScreenViewModel.Context
    @Environment(\.dismiss) private var dismiss
    @State private var draft = SearchScreenFilters()
    @State private var query = ""

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(kind.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Clear") {
                            kind.clear(&draft)
                            apply()
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(doneTitle) { apply() }
                            .fontWeight(.semibold)
                    }
                }
        }
        .onAppear {
            draft = context.viewState.filters
            if kind == .date, draft.dates.isEmpty {
                draft.dates = [.init(dateOperator: .after, day: .now)]
            }
        }
        .onDisappear {
            if kind == .from || kind == .mentions {
                context.send(viewAction: .searchPeople(""))
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch kind {
        case .from:
            peopleList(selection: $draft.senders)
        case .mentions:
            peopleList(selection: $draft.mentions)
        case .in:
            roomList
        case .has:
            hasList
        case .date:
            dateList
        }
    }

    private var doneTitle: String {
        let count = switch kind {
        case .from: draft.senders.count
        case .mentions: draft.mentions.count
        case .in: draft.roomIDs.count
        case .has, .date: 0
        }
        return count > 0 ? "Done (\(count))" : "Done"
    }

    // MARK: People

    private func peopleList(selection: Binding<[String]>) -> some View {
        let people = context.viewState.filterPeople
        let chosen = selection.wrappedValue
        // Keep chosen people on top even when a directory search no longer returns them.
        let missing = chosen.filter { id in !people.contains { $0.id == id } }
            .map { UserProfile(userID: $0, displayName: Self.knownNames[$0]) }
        let rows = missing + people.sorted { chosen.contains($0.id) && !chosen.contains($1.id) }
        return List {
            ForEach(rows) { person in
                Button {
                    Self.knownNames[person.id] = person.displayName ?? person.id
                    toggle(person.id, in: selection)
                } label: {
                    HStack(spacing: 12) {
                        LoadableAvatarImage(url: person.avatarURL,
                                            name: person.displayName,
                                            contentID: person.id,
                                            avatarSize: .user(on: .startChat),
                                            mediaProvider: context.mediaProvider)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(person.displayName ?? person.id)
                                .font(.compound.bodyLG)
                                .foregroundStyle(.compound.textPrimary)
                            if person.displayName != nil {
                                Text(person.id)
                                    .font(.compound.bodySM)
                                    .foregroundStyle(.compound.textSecondary)
                            }
                        }
                        Spacer()
                        checkmark(chosen.contains(person.id))
                    }
                }
            }
        }
        .listStyle(.plain)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search people")
        .autocorrectionDisabled(true)
        .onChange(of: query) { context.send(viewAction: .searchPeople(query)) }
    }

    // MARK: Chats

    private var roomList: some View {
        let trimmed = query.trimmingCharacters(in: .whitespaces).lowercased()
        let rooms = context.viewState.filterRooms.filter { trimmed.isEmpty || $0.title.lowercased().contains(trimmed) }
        let rows = rooms.sorted { draft.roomIDs.contains($0.id) && !draft.roomIDs.contains($1.id) }
        return List {
            ForEach(rows) { room in
                Button {
                    toggle(room.id, in: $draft.roomIDs)
                } label: {
                    HStack(spacing: 12) {
                        RoomAvatarImage(avatar: room.avatar, avatarSize: .room(on: .search), mediaProvider: context.mediaProvider)
                            .accessibilityHidden(true)
                        Text(room.title)
                            .font(.compound.bodyLG)
                            .foregroundStyle(.compound.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        checkmark(draft.roomIDs.contains(room.id))
                    }
                }
            }
        }
        .listStyle(.plain)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search chats")
        .autocorrectionDisabled(true)
    }

    // MARK: Has

    private var hasList: some View {
        List {
            ForEach(SearchScreenHasKind.allCases) { hasKind in
                Button {
                    if let index = draft.has.firstIndex(of: hasKind) {
                        draft.has.remove(at: index)
                    } else {
                        draft.has.append(hasKind)
                    }
                } label: {
                    HStack(spacing: 12) {
                        CompoundIcon(icon(for: hasKind))
                            .foregroundStyle(.compound.iconSecondary)
                        Text(hasKind.title)
                            .font(.compound.bodyLG)
                            .foregroundStyle(.compound.textPrimary)
                        Spacer()
                        checkmark(draft.has.contains(hasKind))
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    private func icon(for kind: SearchScreenHasKind) -> KeyPath<CompoundIcons, Image> {
        switch kind {
        case .image: \.image
        case .video: \.videoCall
        case .link: \.link
        case .file: \.attachment
        case .embed: \.public
        }
    }

    // MARK: Date

    private var dateList: some View {
        List {
            ForEach($draft.dates) { $date in
                HStack(spacing: 8) {
                    Picker("", selection: $date.dateOperator) {
                        ForEach(SearchScreenDateOperator.allCases) { op in
                            Text(op.title).tag(op)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                    DatePicker("", selection: $date.day, in: ...Date.now, displayedComponents: .date)
                        .labelsHidden()
                    Spacer()
                    Button {
                        draft.dates.removeAll { $0.id == date.id }
                    } label: {
                        CompoundIcon(\.close, size: .small, relativeTo: .compound.bodyLG)
                            .foregroundStyle(.compound.iconSecondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove date")
                }
            }
            Button {
                draft.dates.append(.init(dateOperator: .before, day: .now))
            } label: {
                Label("Add date", icon: \.plus)
                    .font(.compound.bodyLGSemibold)
                    .foregroundStyle(.compound.textActionAccent)
            }
        }
        .listStyle(.plain)
    }

    // MARK: Shared

    private func checkmark(_ isOn: Bool) -> some View {
        CompoundIcon(isOn ? \.checkCircleSolid : \.circle, size: .medium, relativeTo: .compound.bodyLG)
            .foregroundStyle(isOn ? Color.compound.iconAccentPrimary : Color.compound.iconTertiary)
            .accessibilityLabel(isOn ? "Selected" : "Not selected")
    }

    private func toggle(_ id: String, in selection: Binding<[String]>) {
        if let index = selection.wrappedValue.firstIndex(of: id) {
            selection.wrappedValue.remove(at: index)
        } else {
            selection.wrappedValue.append(id)
        }
    }

    private func apply() {
        context.send(viewAction: .updateFilters(draft))
        dismiss()
    }
}

private extension Color {
    /// Billie Chat's blue, matching the filter chips in Billie Chat.
    static let billieBlue = Color(red: 37 / 255, green: 99 / 255, blue: 235 / 255)
}
