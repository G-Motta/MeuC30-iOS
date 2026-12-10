import SwiftUI
import UIKit

// Nota de manutenção (v0.2.4): as telas abaixo são quebradas em subviews
// pequenas de propósito. Expressões SwiftUI grandes num único `body`
// estouraram o tempo de type-check do compilador no CI (run #7,
// "unable to type-check this expression in reasonable time" em ANCView e
// EqualizerView). Manter cada subview curta e com tipos explícitos onde
// houver condicional de cor/fonte.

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
                    connectionCard
                    batteryCard
                    resourcesCard
                }
                .padding()
            }
            .navigationTitle("Meu C30")
        }
    }

    private var connectionCard: some View {
        Card(title: "Meu C30", icon: "headphones") {
            Text(ble.connectionState.label)
                .foregroundStyle(.secondary)
            firmwareLine
            connectionActions
            ForEach(ble.devices) { device in
                deviceButton(device)
            }
        }
    }

    @ViewBuilder
    private var firmwareLine: some View {
        if let firmware = ble.observed[0x8309],
           let text = ReadOnlyState.firmwareText(payload: firmware.payload) {
            Text("Firmware (confirmado): \(text)")
                .font(.footnote.monospaced())
        }
    }

    @ViewBuilder
    private var connectionActions: some View {
        if ble.isReady {
            readyActions
        } else if case .scanning = ble.connectionState {
            Button("Cancelar procura") { ble.stopScan() }
                .buttonStyle(.bordered)
        } else {
            Button("Procurar meu fone") { ble.startScan() }
                .buttonStyle(.borderedProminent)
        }
    }

    private var readyActions: some View {
        HStack {
            Spacer()
            Button("Desconectar", role: .destructive) { ble.disconnect() }
        }
    }

    private func deviceButton(_ device: DiscoveredDevice) -> some View {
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

    private var batteryCard: some View {
        Card(title: "Bateria", icon: "battery.75percent") {
            StatusBadge(text: "Estojo confirmado · ordem E/D a distinguir")
            Text("Estojo (8323) confirmado contra o app oficial. Esquerdo (8306) e direito (8307) seguem a documentação aberta do protocolo, mas a ordem ainda não foi distinguida neste aparelho: na captura ambos estavam em 100%. Leitura automática ao conectar e a cada 90s com o app aberto; valor desatualizado aparece esmaecido com o horário, e sem leitura confiável aparece Indisponível.")
                .font(.footnote).foregroundStyle(.secondary)
            BatteryRow(component: .left)
            BatteryRow(component: .right)
            BatteryRow(component: .case_)
            Button("Atualizar bateria") { ble.refreshBattery() }
                .buttonStyle(.bordered)
                .disabled(!ble.canRefreshBattery)
        }
    }

    private var resourcesCard: some View {
        Card(title: "Recursos", icon: "checkmark.shield") {
            Text("Modo ANC/Transparência, EQ e bateria validados neste aparelho. Toque, dois aparelhos, volume dos avisos e cenas ANC liberados com confirmação por releitura. Diagnóstico fica em Controles, no fim da tela.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct BatteryRow: View {
    @EnvironmentObject private var ble: BLEManager
    let component: BatteryComponent

    var body: some View {
        HStack {
            Text(component.label)
            Text(String(format: "(%04X)", component.replyCommand))
                .font(.footnote.monospaced()).foregroundStyle(.secondary)
            Spacer()
            valueText
        }
    }

    @ViewBuilder
    private var valueText: some View {
        let reading = ble.batteryReading(component)
        switch reading.availability {
        case .confirmed:
            if let percent = reading.percent {
                Text("\(percent)%").font(.headline.monospaced())
            } else {
                unavailableText
            }
        case .stale:
            if let percent = reading.percent, let updated = reading.lastUpdated {
                Text("\(percent)% · última leitura \(updated.formatted(date: .omitted, time: .shortened))")
                    .font(.footnote.monospaced()).foregroundStyle(.secondary)
            } else {
                unavailableText
            }
        case .unknown, .unavailable:
            unavailableText
        }
    }

    private var unavailableText: some View {
        Text("Indisponível")
            .font(.footnote).foregroundStyle(.secondary)
    }
}

// MARK: - ANC (modo v0.2.5; cenas liberadas na v0.2.8)

struct ANCView: View {
    @EnvironmentObject private var ble: BLEManager

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ancCard
                }
                .padding()
            }
            .navigationTitle("ANC")
        }
    }

    private var ancCard: some View {
        Card(title: "Cancelamento de ruído", icon: "ear") {
            StatusBadge(text: "Modo e cenas liberados")
            modeLine
            scenesSection
            modeButtons
            sendStateLine
            Text("Um envio por toque, sem repetição automática: a confirmação vem da releitura do fone. Toque numa cena para aplicá-la.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var modeLine: some View {
        if let observed = ble.observed[0x8310],
           let label = ReadOnlyState.ancModeLabel(payload: observed.payload) {
            Text("Modo atual (lido do fone): \(label)")
                .font(.footnote)
        } else {
            Text("Estado atual: não identificado (execute as leituras de diagnóstico).")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var scenesSection: some View {
        if let observed = ble.observed[0x8324],
           let scenes = ReadOnlyState.ancScenes(payload: observed.payload) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Cenas (códigos brutos, sem nomes inventados):")
                    .font(.footnote).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    ForEach(scenes) { scene in
                        Button { ble.setANCScene(code: scene.code) } label: {
                            ANCSceneChip(scene: scene)
                        }
                        .buttonStyle(.plain)
                        .disabled(!ble.canSendControl)
                    }
                }
                Text("Código destacado = cena ativa na resposta 8324.")
                    .font(.caption).foregroundStyle(.secondary)
                if let label = ble.ancSceneSendState.label {
                    Text(label).font(.footnote)
                }
            }
        }
    }

    private var currentMode: ANCMode? {
        ble.observed[0x8310].flatMap { ANCMode.fromReplyPayload($0.payload) }
    }

    private var modeButtons: some View {
        HStack(spacing: 8) {
            ForEach(ANCMode.allCases, id: \.rawValue) { mode in
                modeButton(mode)
            }
        }
    }

    @ViewBuilder
    private func modeButton(_ mode: ANCMode) -> some View {
        if mode == currentMode {
            Button(mode.label) { ble.setANCMode(mode) }
                .buttonStyle(.borderedProminent)
                .disabled(!ble.canSetANCMode)
        } else {
            Button(mode.label) { ble.setANCMode(mode) }
                .buttonStyle(.bordered)
                .disabled(!ble.canSetANCMode)
        }
    }

    @ViewBuilder
    private var sendStateLine: some View {
        if let label = ble.ancModeSendState.label {
            Text(label).font(.footnote)
        } else if ble.isReady && !ble.firmwareS22ConfirmedThisSession {
            Text("Aguardando a leitura automática confirmar o firmware S22 nesta conexão para liberar os botões.")
                .font(.footnote).foregroundStyle(.secondary)
        } else if !ble.isReady {
            Text("Conecte no fone para liberar os botões.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct ANCSceneChip: View {
    let scene: ReadOnlyState.ANCScene

    var body: some View {
        let background: Color = scene.isActive
            ? Color.accentColor.opacity(0.25)
            : Color.secondary.opacity(0.12)
        let font: Font = scene.isActive
            ? Font.footnote.monospaced().bold()
            : Font.footnote.monospaced()
        Text(scene.codeHex)
            .font(font)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(background, in: Capsule())
    }
}

// MARK: - EQ (aplicar liberado para teste na v0.2.6)

struct EqualizerView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var ble: BLEManager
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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    eqCard
                }
                .padding()
            }
            .navigationTitle("Equalizador")
        }
    }

    private var eqCard: some View {
        Card(title: "Equalizador", icon: "waveform") {
            StatusBadge(text: "Validado neste aparelho · sem confirmação de leitura")
            presetLine
            presetButtons
            activeBandHeader
            bandRows
            scaleLabels
            eqActions
            eqSendStatus
        }
    }

    /// Curva atual é a última enviada por completo?
    private var currentCurveWasSent: Bool {
        ble.eqSendState.sentOffsets == EQModel.clamped(appState.eqOffsets)
    }

    @ViewBuilder
    private var eqSendStatus: some View {
        if let label = ble.eqSendState.label {
            Text(label)
                .font(.footnote).foregroundStyle(.secondary)
        }
        if !ble.canApplyEQ && !ble.eqSendState.isInProgress {
            Text("Para aplicar: conecte no fone e aguarde a leitura automática confirmar o firmware nesta sessão.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var presetLine: some View {
        let suffix: String
        if currentCurveWasSent {
            suffix = " · curva enviada ao fone (sem confirmação de leitura)"
        } else if appState.eqHasLocalChanges {
            suffix = " · alterações locais pendentes"
        } else {
            suffix = ""
        }
        return Text("Preset atual: \(appState.eqPresetName)\(suffix)")
            .font(.footnote).foregroundStyle(.secondary)
    }

    private var presetButtons: some View {
        HStack(spacing: 8) {
            ForEach(EQModel.presets, id: \.name) { preset in
                Button(preset.name) {
                    appState.applyPresetLocally(name: preset.name, offsets: preset.offsets)
                }
                .buttonStyle(.bordered).font(.footnote)
            }
        }
    }

    @ViewBuilder
    private var activeBandHeader: some View {
        if let activeBandID,
           let band = EQModel.bands.first(where: { $0.id == activeBandID }) {
            ActiveBandHeader(band: band, valueDB: appState.eqOffsets[band.id])
        } else {
            Text("Arraste uma banda: encaixe de 0,5 dB, marcas a cada 1 dB.")
                .font(.footnote).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }

    private var bandRows: some View {
        VStack(spacing: 12) {
            ForEach(EQModel.bands) { band in
                EQBandRow(
                    band: band,
                    value: appState.eqOffsets[band.id],
                    isActive: activeBandID == band.id,
                    onChange: { setBand(band, to: $0) },
                    onEditing: { editing in
                        activeBandID = editing ? band.id : nil
                    }
                )
            }
        }
    }

    private var scaleLabels: some View {
        HStack {
            Text("-6 dB").font(.caption2).foregroundStyle(.secondary)
            Spacer()
            Text("0").font(.caption2.bold()).foregroundStyle(Color.accentColor)
            Spacer()
            Text("+6 dB").font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 52)
    }

    private var eqActions: some View {
        HStack {
            Button("Restaurar padrão (local)") { appState.resetEQLocally() }
                .buttonStyle(.bordered)
            Spacer()
            Button("Aplicar ao fone") {
                ble.applyEQ(offsets: appState.eqOffsets)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!ble.canApplyEQ)
        }
    }
}

struct ActiveBandHeader: View {
    let band: EQBand
    let valueDB: Double

    var body: some View {
        let formatted: String = EQModel.formattedDB(valueDB)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(band.label)
                .font(.headline.monospaced())
            Text(formatted)
                .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(Color.accentColor)
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel("Banda \(band.label), \(formatted)")
    }
}

struct EQBandRow: View {
    let band: EQBand
    let value: Double
    let isActive: Bool
    let onChange: (Double) -> Void
    let onEditing: (Bool) -> Void

    var body: some View {
        let labelFont: Font = isActive
            ? Font.caption.monospaced().bold()
            : Font.caption.monospaced()
        let background: Color = isActive ? Color.accentColor.opacity(0.12) : Color.clear
        HStack(spacing: 8) {
            Text(band.label)
                .font(labelFont)
                .frame(width: 44, alignment: .trailing)
            VStack(spacing: 0) {
                slider
                EQTickMarks()
            }
            Text(EQModel.formattedDB(value))
                .font(labelFont)
                .frame(width: 64, alignment: .leading)
        }
        .padding(.vertical, 2)
        .background(background, in: RoundedRectangle(cornerRadius: 8))
    }

    private var slider: some View {
        let binding = Binding<Double>(
            get: { value },
            set: { onChange($0) }
        )
        return Slider(
            value: binding,
            in: EQModel.offsetRange,
            step: EQModel.stepDB,
            onEditingChanged: onEditing
        )
    }
}

/// Marcas a cada 1 dB (-6...+6), com a linha do zero destacada.
struct EQTickMarks: View {
    var body: some View {
        HStack(spacing: 0) {
            ForEach(-6...6, id: \.self) { db in
                EQTick(db: db)
            }
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }
}

struct EQTick: View {
    let db: Int

    var body: some View {
        let isZero: Bool = db == 0
        let fill: Color = isZero ? Color.accentColor : Color.secondary.opacity(0.45)
        let width: CGFloat = isZero ? 2 : 1
        let height: CGFloat = isZero ? 10 : 6
        Rectangle()
            .fill(fill)
            .frame(width: width, height: height)
            .frame(maxWidth: .infinity)
    }
}

// MARK: - Controles (liberados na v0.2.8; diagnóstico escondido aqui)

struct ControlsView: View {
    @EnvironmentObject private var ble: BLEManager
    @State private var promptVolumeDraft: Double = 45
    @State private var showMultipointConfirm = false
    @State private var pendingMultipointOn = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    controlsCard
                    diagnosticsLink
                }
                .padding()
            }
            .navigationTitle("Controles")
            .confirmationDialog(
                "Alterar dois aparelhos pode desconectar e reconfigurar o fone. Continuar?",
                isPresented: $showMultipointConfirm, titleVisibility: .visible) {
                Button("Enviar mesmo assim") { ble.setMultipoint(on: pendingMultipointOn) }
                Button("Cancelar", role: .cancel) {}
            }
            .onAppear { syncPromptVolumeDraft() }
            .onChange(of: ble.observed[0x8319]?.payload) { _ in syncPromptVolumeDraft() }
        }
    }

    private func syncPromptVolumeDraft() {
        if let observed = ble.observed[0x8319],
           let percent = ReadOnlyState.percent(payload: observed.payload) {
            promptVolumeDraft = Double(percent)
        }
    }

    private var controlsCard: some View {
        Card(title: "Controles", icon: "slider.horizontal.3") {
            touchRow
            stateLine(ble.touchSendState)
            multipointRow
            stateLine(ble.multipointSendState)
            promptVolumeSection
            stateLine(ble.promptVolumeSendState)
            adaptiveRow
            if !ble.canSendControl {
                Text("Para alterar: conecte no fone e aguarde a leitura automática confirmar o firmware nesta sessão.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func stateLine(_ state: ControlSendState) -> some View {
        if let label = state.label {
            Text(label).font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func observedBool(_ reply: UInt16) -> Bool? {
        guard let observed = ble.observed[reply], observed.payload.count == 2,
              observed.payload[1] <= 1 else { return nil }
        return observed.payload[1] == 1
    }

    private var touchRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Desativar controles de toque")
                Text(observedBool(0x8312) == nil ? "Estado: aguardando leitura"
                     : "Estado lido do fone")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { observedBool(0x8312) ?? false },
                set: { ble.setTouchDisable(on: $0) }))
                .labelsHidden()
                .disabled(!ble.canSendControl || observedBool(0x8312) == nil)
        }
    }

    private var multipointRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Conectar em dois aparelhos")
                Text("Pode desconectar/reconfigurar o fone ao alterar.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { observedBool(0x8314) ?? false },
                set: { pendingMultipointOn = $0; showMultipointConfirm = true }))
                .labelsHidden()
                .disabled(!ble.canSendControl || observedBool(0x8314) == nil)
        }
    }

    private var promptVolumeSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Volume dos avisos de voz")
                Spacer()
                Text("\(Int(promptVolumeDraft))").font(.footnote.monospaced())
            }
            Slider(value: $promptVolumeDraft, in: 0...100, step: 1)
                .disabled(!ble.canSendControl)
            Button("Aplicar volume") { ble.setPromptVolume(Int(promptVolumeDraft)) }
                .buttonStyle(.bordered)
                .disabled(!ble.canSendControl)
        }
    }

    private var adaptiveRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("ANC adaptativo ao ambiente")
                Text(adaptiveStateText)
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: .constant(observedBool(0x8364) ?? false))
                .labelsHidden().disabled(true)
        }
    }

    private var adaptiveStateText: String {
        let state = observedBool(0x8364).map { $0 ? "ligado" : "desligado" } ?? "aguardando leitura"
        return "Somente leitura (\(state)): comando de alteração não confirmado para este aparelho."
    }

    private var diagnosticsLink: some View {
        NavigationLink {
            DiagnosticsView()
        } label: {
            Card(title: "Diagnóstico (avançado)", icon: "stethoscope") {
                Text("Leituras manuais, serviços e log TX/RX, para manutenção.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
    }
}
