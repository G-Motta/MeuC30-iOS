import SwiftUI
import UIKit

struct HomeView: View {
    var body: some View {
        TabView {
            StartView()
                .tabItem { Label("Início", systemImage: "house") }
            ANCView()
                .tabItem { Label("ANC", systemImage: "ear") }
            EqualizerView()
                .tabItem { Label("EQ", systemImage: "waveform") }
            ControlsView()
                .tabItem { Label("Controles", systemImage: "slider.horizontal.3") }
            DiagnosticsView()
                .tabItem { Label("Diagnóstico", systemImage: "list.bullet.rectangle") }
        }
    }
}

// MARK: - Componentes

struct Card<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon).font(.headline)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct StatusBadge: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.caption.bold())
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Color.orange.opacity(0.18), in: Capsule())
            .foregroundStyle(.orange)
    }
}

struct BlockedNote: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "lock.fill")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}

// MARK: - Início / conexão / bateria bruta

struct StartView: View {
    @EnvironmentObject private var ble: BLEManager

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Card(title: "Meu C30", icon: "headphones") {
                        Text(ble.connectionState.label)
                            .foregroundStyle(.secondary)
                        if let firmware = ble.observed[0x8309],
                           let text = ReadOnlyState.firmwareText(payload: firmware.payload) {
                            Text("Firmware (confirmado): \(text)")
                                .font(.footnote.monospaced())
                        }
                        if ble.isReady {
                            HStack {
                                Button(ble.isRunningDiagnostics ? "Lendo…" : "Executar leituras de diagnóstico") {
                                    ble.runDiagnosticReads()
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(ble.isRunningDiagnostics)
                                Spacer()
                                Button("Desconectar", role: .destructive) { ble.disconnect() }
                            }
                            Text("Somente leitura: envia apenas consultas (GET). Nenhum comando de alteração é enviado. Fase: \(ble.diagnosticPhase)")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else if case .scanning = ble.connectionState {
                            Button("Cancelar procura") { ble.stopScan() }
                                .buttonStyle(.bordered)
                        } else {
                            Button("Procurar meu fone") { ble.startScan() }
                                .buttonStyle(.borderedProminent)
                        }
                        ForEach(ble.devices) { device in
                            Button { ble.connect(to: device) } label: {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(device.name).font(.headline)
                                        Text("\(device.candidateReason) · sinal \(device.rssi) dBm")
                                            .font(.footnote).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text("Conectar")
                                }
                            }
                            .buttonStyle(.bordered)
                            .disabled(ble.isReady)
                        }
                    }

                    Card(title: "Bateria", icon: "battery.75percent") {
                        StatusBadge(text: "Estojo confirmado · ordem E/D a distinguir")
                        Text("Estojo (8323) confirmado contra o app oficial. Esquerdo (8306) e direito (8307) seguem a documentação aberta do protocolo, mas a ordem ainda não foi distinguida neste aparelho: na captura ambos estavam em 100%.")
                            .font(.footnote).foregroundStyle(.secondary)
                        ForEach([(UInt16(0x8306), "Esquerdo"), (0x8307, "Direito"), (0x8323, "Estojo")], id: \.0) { command, name in
                            HStack {
                                Text(name)
                                Text(String(format: "(%04X)", command))
                                    .font(.footnote.monospaced()).foregroundStyle(.secondary)
                                Spacer()
                                if let observed = ble.observed[command],
                                   let percent = ReadOnlyState.percent(payload: observed.payload) {
                                    Text("\(percent)%").font(.headline.monospaced())
                                } else if let observed = ble.observed[command] {
                                    Text("payload \(observed.payloadHex)")
                                        .font(.footnote.monospaced())
                                } else {
                                    Text("Não identificado")
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                        }
                        if let last = ble.lastUpdate {
                            Text("Última atualização: \(last.formatted(date: .omitted, time: .standard))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }

                    Card(title: "Recursos", icon: "checkmark.shield") {
                        Text("ANC, EQ, modo jogo, multipoint, toque, filme, volume de avisos e encontrar fone estão previstos na interface, mas bloqueados até validação com captura + teste neste aparelho.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .navigationTitle("Meu C30")
        }
    }
}

// MARK: - ANC (bloqueado)

struct ANCView: View {
    @EnvironmentObject private var ble: BLEManager

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Card(title: "Cancelamento de ruído", icon: "ear") {
                        StatusBadge(text: ValidationStatus.blocked.rawValue)
                        if let observed = ble.observed[0x8310],
                           let label = ReadOnlyState.ancModeLabel(payload: observed.payload) {
                            Text("Modo atual (somente leitura): \(label)")
                                .font(.footnote)
                        } else {
                            Text("Estado atual: não identificado (execute as leituras de diagnóstico).")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        if let observed = ble.observed[0x8324],
                           let scenes = ReadOnlyState.ancScenes(payload: observed.payload) {
                            Text("Cenas (códigos brutos, sem nomes inventados):")
                                .font(.footnote).foregroundStyle(.secondary)
                            HStack(spacing: 8) {
                                ForEach(scenes) { scene in
                                    Text(scene.codeHex)
                                        .font(.footnote.monospaced().bold(scene.isActive))
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(scene.isActive ? Color.accentColor.opacity(0.25) : Color.secondary.opacity(0.12),
                                                    in: Capsule())
                                }
                            }
                            Text("Código destacado = cena ativa na resposta 8324.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 8) {
                            ForEach(["Normal", "ANC", "Transparência"], id: \.self) { title in
                                Button(title) {}.buttonStyle(.bordered).disabled(true)
                            }
                        }
                        BlockedNote(text: "Botões desabilitados: alteração de modo/cena ainda não validada neste aparelho.")
                    }
                }
                .padding()
            }
            .navigationTitle("ANC")
        }
    }
}

// MARK: - EQ local (envio bloqueado)

struct EqualizerView: View {
    @EnvironmentObject private var appState: AppState
    @State private var activeBandID: Int?

    private func setBand(_ band: EQBand, to rawValue: Double) {
        let snapped = EQModel.snapped(rawValue)
        if appState.eqOffsets[band.id] != snapped {
            appState.eqOffsets[band.id] = snapped
            appState.markEQEdited()
            // Feedback leve ao cruzar cada passo de 0,5 dB.
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }

    /// Marcas a cada 1 dB (-6...+6), com a linha do zero destacada.
    private var tickMarks: some View {
        HStack(spacing: 0) {
            ForEach(-6...6, id: \.self) { db in
                Rectangle()
                    .fill(db == 0 ? Color.accentColor : Color.secondary.opacity(0.45))
                    .frame(width: db == 0 ? 2 : 1, height: db == 0 ? 10 : 6)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Card(title: "Equalizador (somente local)", icon: "waveform") {
                        StatusBadge(text: "Envio ao fone bloqueado")
                        Text("Preset atual (visual): \(appState.eqPresetName)\(appState.eqHasLocalChanges ? " · alterações locais pendentes" : "")")
                            .font(.footnote).foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            ForEach(EQModel.presets, id: \.name) { preset in
                                Button(preset.name) {
                                    appState.applyPresetLocally(name: preset.name, offsets: preset.offsets)
                                }
                                .buttonStyle(.bordered).font(.footnote)
                            }
                        }
                        if let activeBandID,
                           let band = EQModel.bands.first(where: { $0.id == activeBandID }) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(band.label)
                                    .font(.headline.monospaced())
                                Text(EQModel.formattedDB(appState.eqOffsets[band.id]))
                                    .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(Color.accentColor)
                            }
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel("Banda \(band.label), \(EQModel.formattedDB(appState.eqOffsets[band.id]))")
                        } else {
                            Text("Arraste uma banda: encaixe de 0,5 dB, marcas a cada 1 dB.")
                                .font(.footnote).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                        }
                        ForEach(EQModel.bands) { band in
                            HStack(spacing: 8) {
                                Text(band.label)
                                    .font(.caption.monospaced().bold(activeBandID == band.id))
                                    .frame(width: 44, alignment: .trailing)
                                VStack(spacing: 0) {
                                    Slider(value: Binding(
                                        get: { appState.eqOffsets[band.id] },
                                        set: { setBand(band, to: $0) }
                                    ), in: EQModel.offsetRange, step: EQModel.stepDB) { editing in
                                        activeBandID = editing ? band.id : nil
                                    }
                                    tickMarks
                                }
                                Text(EQModel.formattedDB(appState.eqOffsets[band.id]))
                                    .font(.caption.monospaced().bold(activeBandID == band.id))
                                    .frame(width: 64, alignment: .leading)
                            }
                            .padding(.vertical, 2)
                            .background(activeBandID == band.id ? Color.accentColor.opacity(0.12) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 8))
                        }
                        HStack {
                            Text("-6 dB").font(.caption2).foregroundStyle(.secondary)
                            Spacer()
                            Text("0").font(.caption2.bold()).foregroundStyle(Color.accentColor)
                            Spacer()
                            Text("+6 dB").font(.caption2).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 52)
                        HStack {
                            Button("Restaurar padrão (local)") { appState.resetEQLocally() }
                                .buttonStyle(.bordered)
                            Spacer()
                            Button("Aplicar ao fone") {}
                                .buttonStyle(.borderedProminent)
                                .disabled(true)
                        }
                        BlockedNote(text: "Aplicar está desabilitado até o comando de EQ ser validado neste aparelho. Os ajustes acima são apenas locais.")
                    }
                }
                .padding()
            }
            .navigationTitle("Equalizador")
        }
    }
}

// MARK: - Controles (bloqueados)

struct ControlsView: View {
    @EnvironmentObject private var ble: BLEManager

    private func row(_ title: String, replyCommand: UInt16?) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let replyCommand, let observed = ble.observed[replyCommand] {
                    Text("Resposta bruta: payload \(observed.payloadHex)")
                        .font(.caption.monospaced()).foregroundStyle(.secondary)
                } else {
                    Text("Estado: não identificado")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Toggle("", isOn: .constant(false)).labelsHidden().disabled(true)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Card(title: "Controles", icon: "slider.horizontal.3") {
                        StatusBadge(text: ValidationStatus.blocked.rawValue)
                        row("ANC adaptativo ao ambiente", replyCommand: 0x8364)
                        row("Modo jogo", replyCommand: 0x830E)
                        row("Conectar em dois aparelhos", replyCommand: 0x8314)
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Desativar controles de toque")
                                if let observed = ble.observed[0x8312],
                                   let label = ReadOnlyState.touchDisableLabel(payload: observed.payload) {
                                    Text("Estado (somente leitura): \(label)")
                                        .font(.caption).foregroundStyle(.secondary)
                                } else {
                                    Text("Estado: não identificado")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Toggle("", isOn: .constant(false)).labelsHidden().disabled(true)
                        }
                        row("Modo filme", replyCommand: 0x8327)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Volume dos avisos de voz")
                            if let observed = ble.observed[0x8319],
                               let percent = ReadOnlyState.percent(payload: observed.payload) {
                                Text("Valor atual (somente leitura): \(percent)")
                                    .font(.caption).foregroundStyle(.secondary)
                                Slider(value: .constant(Double(percent)), in: 0...100).disabled(true)
                            } else {
                                Text("Estado: não identificado")
                                    .font(.caption).foregroundStyle(.secondary)
                                Slider(value: .constant(0), in: 0...100).disabled(true)
                            }
                        }
                        BlockedNote(text: "Interruptores desabilitados até cada comando ser validado. Nenhum estado é fingido.")
                    }
                    Card(title: "Encontrar fones", icon: "location") {
                        Text("Antes de qualquer som de localização, tire os fones do ouvido.")
                            .font(.footnote).foregroundStyle(.secondary)
                        HStack {
                            Button("Encontrar esquerdo") {}.buttonStyle(.bordered).disabled(true)
                            Button("Parar esquerdo") {}.buttonStyle(.bordered).disabled(true)
                        }
                        HStack {
                            Button("Encontrar direito") {}.buttonStyle(.bordered).disabled(true)
                            Button("Parar direito") {}.buttonStyle(.bordered).disabled(true)
                        }
                        BlockedNote(text: "Bloqueado: comandos 033A/033B são hipótese, sem prova neste aparelho.")
                    }
                }
                .padding()
            }
            .navigationTitle("Controles")
        }
    }
}
