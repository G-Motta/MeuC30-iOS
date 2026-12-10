import SwiftUI
import UIKit

struct DiagnosticsView: View {
    @EnvironmentObject private var ble: BLEManager
    @State private var exportURL: URL?

    var body: some View {
            ScrollView {
                VStack(spacing: 16) {
                    Card(title: "Diagnostic reads", icon: "stethoscope") {
                        Text("Sends read-only queries (GET), one at a time. A Bluetooth write confirmation is not command execution: the reply deadline only starts after that confirmation.")
                        Text("Phase: \(ble.diagnosticPhase)")
                            .font(.footnote.bold())
                            .font(.footnote).foregroundStyle(NColor.windowGrey)
                        Button(ble.isRunningDiagnostics ? "Running…" : "Run reads") {
                            ble.runDiagnosticReads()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!ble.isReady || ble.isRunningDiagnostics)
                        ForEach(CommandRegistry.diagnosticGets) { spec in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(spec.name).font(.footnote.bold())
                                    Spacer()
                                    Text(spec.getCommand.map { String(format: "%04X", $0) } ?? "—")
                                        .font(.caption.monospaced()).foregroundStyle(NColor.windowGrey)
                                }
                                Text(ble.readResults[spec.id]?.label ?? ReadResult.notRun.label)
                                    .font(.caption).foregroundStyle(NColor.windowGrey)
                            }
                        }
                    }

                    Card(title: "Services & characteristics", icon: "antenna.radiowaves.left.and.right") {
                        Text("Notify on 1102: \(ble.notifyEnabled ? "enabled and confirmed" : "not confirmed")")
                            .font(.footnote)
                        if ble.servicesInfo.isEmpty {
                            Text("No services discovered yet. Connect to the earbuds.")
                                .font(.footnote).foregroundStyle(NColor.windowGrey)
                        }
                        ForEach(ble.servicesInfo) { service in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(service.id).font(.caption.monospaced().bold())
                                ForEach(service.characteristics, id: \.self) { characteristic in
                                    Text(characteristic)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(NColor.windowGrey)
                                }
                            }
                        }
                        BlockedNote(text: "FF12 is treated as unknown/protected: the app never writes to it or subscribes to its notify.")
                    }

                    Card(title: "TX/RX log", icon: "list.bullet.rectangle") {
                        HStack(spacing: 8) {
                            Button("Copy log") {
                                UIPasteboard.general.string = ble.logger.exportText
                            }
                            .buttonStyle(.bordered)
                            Button("Export TXT") { exportLog() }
                                .buttonStyle(.bordered)
                            Button("Clear", role: .destructive) { ble.logger.clear() }
                                .buttonStyle(.bordered)
                        }
                        if let exportURL {
                            ShareLink(item: exportURL) {
                                Label("Share TXT", systemImage: "square.and.arrow.up")
                            }
                        }
                        ScrollView {
                            Text(ble.logger.entries.suffix(120).map(\.formatted).joined(separator: "\n"))
                                .font(.caption2.monospaced())
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: 220)
                    }
                }
                .padding()
            }
            .navigationTitle("Diagnostics")
            .nScreen()
    }

    private func exportLog() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("NothingX-diagnostics.txt")
        try? ble.logger.exportText.write(to: url, atomically: true, encoding: .utf8)
        exportURL = url
    }
}
