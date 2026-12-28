import SwiftUI

struct DiagnosticsSettingsView: View {
    @ObservedObject private var logs = LogExporter.shared
    @State private var isExportingLogs = false
    @State private var exportedLogURL: URL?
    @State private var showLogExportError = false
    @State private var logExportError: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let until = logs.extraUntil {
                LabeledContent("Extra diagnostics") {
                    HStack {
                        Text("Until \(until.formatted(date: .omitted, time: .shortened)) · \(logs.extraCount) sound checks")
                            .font(.caption)
                        Button("Stop and clear") { logs.stopExtraDiagnostics() }
                            .help("Stops extra sound checks and deletes their saved timing details.")
                            .accessibilityIdentifier("diagnostics.stopExtra")
                    }
                }
                .help("Extra sound timing and playback results stay on this Mac until the time shown.")
            }
            if logs.extraClearFailed {
                Text("Couldn’t clear extra diagnostics. Try again.")
                    .foregroundStyle(AppTheme.Status.error)
                Button("Try again") { logs.stopExtraDiagnostics() }
                    .help("Tries to remove the temporary sound details again.")
            }
            LabeledContent {
                HStack(spacing: 8) {
                    if let url = exportedLogURL {
                        Button("Show in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }

                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(AppTheme.Status.positive)
                    }

                    Button("Export") {
                        exportDiagnosticLogs()
                    }
                    .disabled(isExportingLogs)
                }
            } label: {
                HStack(spacing: 4) {
                    if isExportingLogs {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text("Export Logs")
                }
            }
        }
        .alert("Export Failed", isPresented: $showLogExportError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(logExportError)
        }
    }

    private func exportDiagnosticLogs() {
        isExportingLogs = true
        exportedLogURL = nil

        Task {
            do {
                let url = try await LogExporter.shared.exportLogs()
                await MainActor.run {
                    exportedLogURL = url
                    isExportingLogs = false
                }
            } catch {
                await MainActor.run {
                    logExportError = error.localizedDescription
                    showLogExportError = true
                    isExportingLogs = false
                }
            }
        }
    }
}
