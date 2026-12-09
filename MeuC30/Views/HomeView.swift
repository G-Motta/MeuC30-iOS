import SwiftUI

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
                           let text = String(bytes: firmware.payload, encoding: .ascii) {
                            Text("Resposta de firmware (bruta): \(text)")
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

                    Card(title: "Bateria — leituras brutas", icon: "battery.75percent") {
                        StatusBadge(text: "Componentes não identificados")
                        Text("Os valores abaixo são respostas brutas por comando. Qual é esquerdo, direito ou estojo só será afirmado depois de comparar com o app oficial no mesmo momento.")
                            .font(.footnote).foregroundStyle(.secondary)
                        ForEach([UInt16(0x8306), 0x8307, 0x8323], id: \.self) { command in
                            HStack {
                                Text(String(format: "Comando %04X", command))
                                    .font(.footnote.monospaced())
                                Spacer()
                                if let observed = ble.observed[command] {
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
                        if let observed = ble.observed[0x8310] {
                            Text("Resposta bruta da consulta 0310: payload \(observed.payloadHex) (significado não confirmado)")
                                .font(.footnote.monospaced())
                        } else {
                            Text("Estado atual: não identificado (execute as leituras de diagnóstico).")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 8) {
                            ForEach(["Desligado", "ANC", "Transparência"], id: \.self) { title in
                                Button(title) {}.buttonStyle(.bordered).disabled(true)
                            }
                        }
                        BlockedNote(text: "Botões desabilitados: valores de modo/cena ainda não comprovados neste aparelho.")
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
                        ForEach(EQModel.bands) { band in
                            HStack {
                                Text(band.label)
                                    .font(.caption.monospaced())
                                    .frame(width: 44, alignment: .trailing)
                                Slider(value: Binding(
                                    get: { appState.eqOffsets[band.id] },
                                    set: { appState.eqOffsets[band.id] = $0; appState.markEQEdited() }
                                ), in: EQModel.offsetRange, step: 0.5)
                                Text(String(format: "%+.1f dB", appState.eqOffsets[band.id]))
                                    .font(.caption.monospaced())
                                    .frame(width: 64, alignment: .leading)
                            }
                        }
                        HStack {
                            Button("Restaurar padrão (local)") { appState.resetEQLocally() }
                                .buttonStyle(.bordered)
                            Spacer()
                            Button("Aplicar ao fone") {}
                                .buttonStyle(.borderedProminent)
                                .disabled(true)
                        }
                        BlockedNote(text: "Aplicar está desabilitado até o protocolo de EQ ser capturado do app oficial e testado banda a banda.")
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
                        row("Desativar controles de toque", replyCommand: 0x8312)
                        row("Modo filme", replyCommand: 0x8327)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Volume dos avisos de voz")
                            if let observed = ble.observed[0x8319] {
                                Text("Resposta bruta: payload \(observed.payloadHex)")
                                    .font(.caption.monospaced()).foregroundStyle(.secondary)
                            }
                            Slider(value: .constant(0), in: 0...100).disabled(true)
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
