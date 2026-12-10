import SwiftUI
import UIKit

struct DiagnosticsView: View {
    @EnvironmentObject private var ble: BLEManager
    @State private var exportURL: URL?

    var body: some View {
            ScrollView {
                VStack(spacing: 16) {
                    Card(title: "Leituras de diagnóstico", icon: "stethoscope") {
                        Text("Envia somente consultas (GET), uma por vez. Escrita confirmada pelo Bluetooth não é comando executado: o prazo de resposta só começa após essa confirmação.")
                        Text("Fase atual: \(ble.diagnosticPhase)")
                            .font(.footnote.bold())
                            .font(.footnote).foregroundStyle(NColor.windowGrey)
                        Button(ble.isRunningDiagnostics ? "Executando…" : "Executar leituras") {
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

                    Card(title: "Serviços e características", icon: "antenna.radiowaves.left.and.right") {
                        Text("Notify em 1102: \(ble.notifyEnabled ? "habilitado e confirmado" : "não confirmado")")
                            .font(.footnote)
                        if ble.servicesInfo.isEmpty {
                            Text("Nenhum serviço descoberto ainda. Conecte no fone.")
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
                        BlockedNote(text: "FF12 é tratado como desconhecido/protegido: o app nunca escreve nem assina notify nele.")
                    }

                    Card(title: "Log TX/RX", icon: "list.bullet.rectangle") {
                        HStack(spacing: 8) {
                            Button("Copiar log") {
                                UIPasteboard.general.string = ble.logger.exportText
                            }
                            .buttonStyle(.bordered)
                            Button("Exportar TXT") { exportLog() }
                                .buttonStyle(.bordered)
                            Button("Limpar", role: .destructive) { ble.logger.clear() }
                                .buttonStyle(.bordered)
                        }
                        if let exportURL {
                            ShareLink(item: exportURL) {
                                Label("Compartilhar TXT", systemImage: "square.and.arrow.up")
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
            .navigationTitle("Diagnóstico")
            .nScreen()
    }

    private func exportLog() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MeuC30-diagnostico.txt")
        try? ble.logger.exportText.write(to: url, atomically: true, encoding: .utf8)
        exportURL = url
    }
}
