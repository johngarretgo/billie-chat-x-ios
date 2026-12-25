//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Combine
import MetricKit
import SwiftUI

/// Saves crash reports from MetricKit and uncaught exceptions as `.log` files beside the app's logs,
/// so Report a problem sends them and Settings → Crash reports can share them.
final class BillieCrashReports: NSObject, MXMetricManagerSubscriber {
    static let shared = BillieCrashReports()
    
    private nonisolated static let filePrefix = "billie-crash-"
    private static let seenKey = "billie.crashReports.seen"
    
    /// Fires with a report's file name when a new crash report is saved.
    let newReportSubject = CurrentValueSubject<String?, Never>(nil)
    
    static var directory: URL {
        Tracing.logsDirectory
    }
    
    /// Saved crash reports, newest first.
    static var reports: [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory,
                                                                  includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files
            .filter { $0.lastPathComponent.hasPrefix(filePrefix) }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
    
    func start() {
        NSSetUncaughtExceptionHandler { exception in
            BillieCrashReports.writeException(exception)
        }
        MXMetricManager.shared.add(self)
        save(MXMetricManager.shared.pastDiagnosticPayloads.compactMap(Self.entry))
    }
    
    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let entries = payloads.compactMap(Self.entry)
        Task { @MainActor in self.save(entries) }
    }
    
    // MARK: - Private
    
    private struct Entry: Sendable {
        let key: String
        let name: String
        let text: String
        let crashCount: Int
        let hangCount: Int
    }
    
    private nonisolated static func entry(from payload: MXDiagnosticPayload) -> Entry? {
        let crashes = payload.crashDiagnostics ?? []
        let hangs = payload.hangDiagnostics ?? []
        let others = (payload.cpuExceptionDiagnostics?.count ?? 0) + (payload.diskWriteExceptionDiagnostics?.count ?? 0)
        guard crashes.count + hangs.count + others > 0 else { return nil }
        
        let stamp = Int(payload.timeStampEnd.timeIntervalSince1970)
        var text = "Billie Chat X diagnostic report\n"
        text += "Period: \(payload.timeStampBegin) – \(payload.timeStampEnd)\n"
        for crash in crashes {
            text += summary(of: crash)
        }
        text += "\nFull report (JSON):\n"
        text += String(data: payload.jsonRepresentation(), encoding: .utf8) ?? ""
        return Entry(key: "\(stamp)-\(crashes.count)-\(hangs.count)-\(others)",
                     name: "\(filePrefix)\(stamp)-metrickit.log",
                     text: text,
                     crashCount: crashes.count,
                     hangCount: hangs.count)
    }
    
    private func save(_ entries: [Entry]) {
        var seen = Set(UserDefaults.standard.stringArray(forKey: Self.seenKey) ?? [])
        
        for entry in entries where !seen.contains(entry.key) {
            seen.insert(entry.key)
            write(entry.text, name: entry.name)
            MXLog.error("Crash report saved: \(entry.name) (\(entry.crashCount) crashes, \(entry.hangCount) hangs)")
            if entry.crashCount > 0 {
                newReportSubject.send(entry.name)
            }
        }
        
        UserDefaults.standard.set(Array(seen.suffix(200)), forKey: Self.seenKey)
    }
    
    private nonisolated static func summary(of crash: MXCrashDiagnostic) -> String {
        var lines = ["", "Crash"]
        lines.append("App version: \(crash.applicationVersion) (\(crash.metaData.applicationBuildVersion))")
        lines.append("OS: \(crash.metaData.osVersion), device: \(crash.metaData.deviceType)")
        if let type = crash.exceptionType { lines.append("Exception type: \(type)") }
        if let code = crash.exceptionCode { lines.append("Exception code: \(code)") }
        if let signal = crash.signal { lines.append("Signal: \(signal)") }
        if let reason = crash.terminationReason { lines.append("Termination reason: \(reason)") }
        if let message = crash.virtualMemoryRegionInfo { lines.append("VM region: \(message)") }
        return lines.joined(separator: "\n") + "\n"
    }
    
    private func write(_ text: String, name: String) {
        let url = Self.directory.appending(component: name)
        try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: url, options: .atomic)
    }
    
    private nonisolated static func writeException(_ exception: NSException) {
        let stamp = Int(Date().timeIntervalSince1970)
        var text = "Billie Chat X uncaught exception\n"
        text += "Version: \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? "?") "
        text += "(\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") ?? "?"))\n"
        text += "Name: \(exception.name.rawValue)\nReason: \(exception.reason ?? "none")\n\n"
        text += exception.callStackSymbols.joined(separator: "\n")
        let directory = Tracing.logsDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: directory.appending(component: "\(filePrefix)\(stamp)-exception.log"))
    }
}

/// Settings → Crash reports: the saved reports, each shareable (for example by AirDrop).
struct BillieCrashReportsScreen: View {
    @Environment(\.dismiss) private var dismiss
    /// Shown inside the settings window rather than as its own sheet.
    var isEmbedded = false
    @State private var reports = BillieCrashReports.reports
    
    var body: some View {
        BillieEmbeddedPage(isEmbedded: isEmbedded) {
            Form {
                if reports.isEmpty {
                    Text("No crash reports yet. iPhone delivers a report the next time the app opens after a crash; it can take a few minutes.")
                        .font(.compound.bodyMD)
                        .foregroundStyle(.compound.textSecondary)
                } else {
                    Section {
                        ShareLink(items: reports) {
                            Label("Share all (\(reports.count))", icon: \.shareIos)
                        }
                    }
                    Section {
                        ForEach(reports, id: \.self) { url in
                            ShareLink(item: url) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(title(for: url))
                                        .font(.compound.bodyLG)
                                        .foregroundStyle(.compound.textPrimary)
                                    Text(url.lastPathComponent)
                                        .font(.compound.bodySM)
                                        .foregroundStyle(.compound.textSecondary)
                                }
                            }
                        }
                    }
                }
            }
            .compoundList()
            .navigationTitle("Crash reports")
            .billiePageTitle()
            .toolbar {
                if !isEmbedded {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.actionDone) { dismiss() }
                    }
                }
            }
            .onAppear { reports = BillieCrashReports.reports }
        }
    }
    
    private func title(for url: URL) -> String {
        let parts = url.deletingPathExtension().lastPathComponent.split(separator: "-")
        guard parts.count >= 3, let seconds = TimeInterval(parts[2]) else { return url.lastPathComponent }
        let kind = parts.count > 3 && parts[3] == "exception" ? "Exception" : "Crash report"
        return "\(kind) · \(Date(timeIntervalSince1970: seconds).formatted(date: .abbreviated, time: .shortened))"
    }
}
