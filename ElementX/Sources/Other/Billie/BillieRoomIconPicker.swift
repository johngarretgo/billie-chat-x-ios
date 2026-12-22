//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

/// A stock room picture: a white Phosphor icon on a colour, bundled in `BillieRoomIcons/<file>.png`.
struct BillieRoomIcon: Identifiable {
    let file: String
    let title: String

    var id: String { file }

    var bundleURL: URL? {
        Bundle.main.url(forResource: file, withExtension: "png", subdirectory: "BillieRoomIcons")
    }

    static let all: [BillieRoomIcon] = [
        .init(file: "general", title: "General"), .init(file: "announcements", title: "Announcements"),
        .init(file: "finance", title: "Finance"), .init(file: "accounting", title: "Accounting"),
        .init(file: "treasury", title: "Treasury"), .init(file: "collections", title: "Collections"),
        .init(file: "fundraising", title: "Fundraising"), .init(file: "sales", title: "Sales"),
        .init(file: "marketing", title: "Marketing"), .init(file: "partnerships", title: "Partnerships"),
        .init(file: "support", title: "Support"), .init(file: "people-hr", title: "People & HR"),
        .init(file: "hiring", title: "Hiring"), .init(file: "engineering", title: "Engineering"),
        .init(file: "design", title: "Design"), .init(file: "data", title: "Data"),
        .init(file: "operations", title: "Operations"), .init(file: "legal", title: "Legal"),
        .init(file: "risk-compliance", title: "Risk & compliance"), .init(file: "social", title: "Social")
    ]

    /// A temporary copy of the picture, so the upload preprocessing never touches the app bundle.
    func temporaryCopy() -> URL? {
        guard let bundleURL else { return nil }
        let directory = URL.temporaryDirectory.appending(path: "billie-room-icons/\(UUID().uuidString)")
        let copy = directory.appending(path: "\(file).png")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: bundleURL, to: copy)
            return copy
        } catch {
            MXLog.error("Failed copying stock room icon \(file): \(error)")
            return nil
        }
    }
}

/// The "Choose an icon" sheet offered beside Take photo / Choose photo for a room's picture.
struct BillieRoomIconPicker: View {
    let onSelect: (URL) -> Void

    @Environment(\.dismiss) private var dismiss

    private let columns = [GridItem(.adaptive(minimum: 84), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(BillieRoomIcon.all) { icon in
                        Button {
                            if let url = icon.temporaryCopy() {
                                onSelect(url)
                            }
                            dismiss()
                        } label: {
                            iconCell(icon)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .background(Color.compound.bgCanvasDefault)
            .navigationTitle("Choose an icon")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.actionCancel) { dismiss() }
                }
            }
        }
    }

    private func iconCell(_ icon: BillieRoomIcon) -> some View {
        VStack(spacing: 6) {
            if let url = icon.bundleURL, let image = UIImage(contentsOfFile: url.path(percentEncoded: false)) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 60, height: 60)
                    .clipShape(Circle())
            }
            Text(icon.title)
                .font(.compound.bodySM)
                .foregroundStyle(.compound.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
