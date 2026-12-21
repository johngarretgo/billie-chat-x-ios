//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

/// The source of an HTML attachment; Quick Look shows the page itself, this is the "switch to source" (as in Billie Chat's viewer).
struct BillieHTMLSourceView: View {
    let fileURL: URL
    let filename: String
    @State private var source: String?
    @State private var wrapsLines = true
    @Environment(\.dismiss) private var dismiss

    static func isHTML(filename: String?) -> Bool {
        guard let ext = filename?.split(separator: ".").last?.lowercased() else { return false }
        return ["html", "htm", "xhtml"].contains(ext)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let source {
                    ScrollView(wrapsLines ? .vertical : [.vertical, .horizontal]) {
                        Text(source)
                            .font(.system(.footnote, design: .monospaced))
                            .foregroundStyle(.compound.textPrimary)
                            .textSelection(.enabled)
                            .frame(maxWidth: wrapsLines ? .infinity : nil, alignment: .leading)
                            .padding(16)
                    }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle(filename)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("View page") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Toggle("Wrap lines", isOn: $wrapsLines)
                        Button {
                            UIPasteboard.general.string = source
                        } label: {
                            Label(L10n.actionCopy, icon: \.copy)
                        }
                    } label: {
                        CompoundIcon(\.overflowHorizontal)
                    }
                }
            }
            .task { await load() }
        }
    }

    private func load() async {
        let url = fileURL
        let text = await Task.detached {
            guard let data = try? Data(contentsOf: url) else { return "" }
            // Very large files are cut so the text view stays responsive.
            let limited = data.prefix(1_000_000)
            return String(decoding: limited, as: UTF8.self) + (data.count > limited.count ? "\n\n… (file cut at 1 MB)" : "")
        }.value
        source = text
    }
}
