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
        .toolbarBackground(NColor.black, for: .tabBar)
        .toolbarColorScheme(.dark, for: .tabBar)
    }
}

// MARK: - Componentes

struct Card<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title.uppercased(), systemImage: icon)
                .font(NFont.label()).tracking(2)
                .foregroundStyle(NColor.windowGrey)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(NSpace.lg)
        .background(NColor.black)
        .overlay(Rectangle().stroke(NColor.divider, lineWidth: 1))
    }
}

struct StatusBadge: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(NFont.label(10)).tracking(1.5)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .overlay(Rectangle().stroke(NColor.windowGrey.opacity(0.6), lineWidth: 1))
            .foregroundStyle(NColor.windowGrey)
    }
}

struct BlockedNote: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "lock.fill")
            .font(.footnote)
            .foregroundStyle(NColor.windowGrey)
    }
}

// MARK: - Início (Etapa 1 Nothing UI, v0.3.0)

struct StartView: View {
    @EnvironmentObject private var ble: BLEManager

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NSpace.xl) {
                    header
                    connectionSection
                    batterySection
                }
                .padding(.horizontal, NSpace.margin)
                .padding(.vertical, NSpace.xl)
            }
            .navigationBarHidden(true)
            .nScreen()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: NSpace.sm) {
            HStack(alignment: .firstTextBaseline, spacing: NSpace.sm) {
                Text("MEU C30")
                    .font(NFont.mono(24, weight: .bold))
                    .tracking(2)
                Circle().fill(NColor.red).frame(width: 8, height: 8)
                Spacer()
                Text("SOUNDPEATS")
                    .font(NFont.label(10)).tracking(2)
                    .foregroundStyle(NColor.windowGrey)
            }
            NDivider()
            connectionStateLine
        }
    }

    private var connectionStateLine: some View {
        HStack(spacing: NSpace.sm) {
            Circle()
                .fill(ble.isReady ? NColor.white : NColor.windowGrey.opacity(0.5))
                .frame(width: 7, height: 7)
            Text(ble.connectionState.label.uppercased())
                .font(NFont.label(11)).tracking(1.5)
                .foregroundStyle(NColor.windowGrey)
            Spacer()
        }
    }

    private var connectionSection: some View {
        VStack(alignment: .leading, spacing: NSpace.md) {
            NSectionLabel(text: "Conexão")
            firmwareRow
            connectionActions
            ForEach(ble.devices) { device in
                deviceTile(device)
                NDivider()
            }
        }
    }

    @ViewBuilder
    private var firmwareRow: some View {
        if let firmware = ble.observed[0x8309],
           let text = ReadOnlyState.firmwareText(payload: firmware.payload) {
            NSpecRow(label: "Firmware", value: text)
        }
    }

    @ViewBuilder
    private var connectionActions: some View {
        if ble.isReady {
            NButton(title: "Desconectar", destructive: true) { ble.disconnect() }
        } else if case .scanning = ble.connectionState {
            NButton(title: "Cancelar procura") { ble.stopScan() }
        } else {
            NButton(title: "Procurar meu fone", filled: true) { ble.startScan() }
        }
    }

    private func deviceTile(_ device: DiscoveredDevice) -> some View {
        NListTile(
            title: device.name,
            detail: "\(device.candidateReason) · \(device.rssi) dBm"
        ) { ble.connect(to: device) }
        .disabled(ble.isReady)
        .opacity(ble.isReady ? 0.35 : 1)
    }

    private var batterySection: some View {
        VStack(alignment: .leading, spacing: NSpace.lg) {
            NSectionLabel(text: "Bateria")
            BatteryRow(component: .left)
            BatteryRow(component: .right)
            BatteryRow(component: .case_)
            NButton(title: "Atualizar bateria") { ble.refreshBattery() }
                .disabled(!ble.canRefreshBattery)
        }
    }
}

struct BatteryRow: View {
    @EnvironmentObject private var ble: BLEManager
    let component: BatteryComponent

    var body: some View {
        let reading = ble.batteryReading(component)
        VStack(alignment: .leading, spacing: NSpace.sm) {
            HStack(alignment: .firstTextBaseline) {
                Text(component.label.uppercased())
                    .font(NFont.label()).tracking(2)
                    .foregroundStyle(NColor.windowGrey)
                Spacer()
                valueText(reading)
            }
            NBatteryBar(percent: barPercent(reading),
                        dimmed: reading.availability == .stale)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText(reading))
    }

    private func barPercent(_ reading: BatteryReading) -> Int? {
        switch reading.availability {
        case .confirmed, .stale: return reading.percent
        case .unknown, .unavailable: return nil
        }
    }

    @ViewBuilder
    private func valueText(_ reading: BatteryReading) -> some View {
        switch reading.availability {
        case .confirmed:
            if let percent = reading.percent {
                Text("\(percent)%").font(NFont.mono(28, weight: .bold))
            } else {
                unavailableText
            }
        case .stale:
            if let percent = reading.percent, let updated = reading.lastUpdated {
                Text("\(percent)% · \(updated.formatted(date: .omitted, time: .shortened))")
                    .font(NFont.mono(15))
                    .foregroundStyle(NColor.windowGrey)
            } else {
                unavailableText
            }
        case .unknown, .unavailable:
            unavailableText
        }
    }

    private var unavailableText: some View {
        Text("INDISPONÍVEL")
            .font(NFont.label(11)).tracking(1.5)
            .foregroundStyle(NColor.windowGrey)
    }

    private func accessibilityText(_ reading: BatteryReading) -> String {
        switch reading.availability {
        case .confirmed:
            return "\(component.label): \(reading.percent.map { "\($0) por cento" } ?? "indisponível")"
        case .stale:
            return "\(component.label): última leitura \(reading.percent.map { "\($0) por cento" } ?? "indisponível")"
        case .unknown, .unavailable:
            return "\(component.label): indisponível"
        }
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
            .nScreen()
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
                .font(.caption).foregroundStyle(NColor.windowGrey)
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
                .font(.footnote).foregroundStyle(NColor.windowGrey)
        }
    }

    @ViewBuilder
    private var scenesSection: some View {
        if let observed = ble.observed[0x8324],
           let scenes = ReadOnlyState.ancScenes(payload: observed.payload) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Cenas (códigos brutos, sem nomes inventados):")
                    .font(.footnote).foregroundStyle(NColor.windowGrey)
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
                    .font(.caption).foregroundStyle(NColor.windowGrey)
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
                .font(.footnote).foregroundStyle(NColor.windowGrey)
        } else if !ble.isReady {
            Text("Conecte no fone para liberar os botões.")
                .font(.footnote).foregroundStyle(NColor.windowGrey)
        }
    }
}

struct ANCSceneChip: View {
    let scene: ReadOnlyState.ANCScene

    var body: some View {
        let background: Color = scene.isActive
            ? NColor.white
            : Color.clear
        let font: Font = scene.isActive
            ? Font.footnote.monospaced().bold()
            : Font.footnote.monospaced()
        Text(scene.codeHex)
            .font(font)
            .foregroundStyle(scene.isActive ? NColor.black : NColor.white)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(background)
            .overlay(Rectangle().stroke(NColor.windowGrey.opacity(0.6), lineWidth: 1))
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
            .nScreen()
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
                .font(.footnote).foregroundStyle(NColor.windowGrey)
        }
        if !ble.canApplyEQ && !ble.eqSendState.isInProgress {
            Text("Para aplicar: conecte no fone e aguarde a leitura automática confirmar o firmware nesta sessão.")
                .font(.footnote).foregroundStyle(NColor.windowGrey)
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
            .font(.footnote).foregroundStyle(NColor.windowGrey)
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
                .font(.footnote).foregroundStyle(NColor.windowGrey)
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
            Text("-6 dB").font(.caption2).foregroundStyle(NColor.windowGrey)
            Spacer()
            Text("0").font(.caption2.bold()).foregroundStyle(NColor.white)
            Spacer()
            Text("+6 dB").font(.caption2).foregroundStyle(NColor.windowGrey)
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
                .foregroundStyle(NColor.white)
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
        let background: Color = isActive ? NColor.faint : Color.clear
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
        .background(background)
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
        let fill: Color = isZero ? NColor.white : NColor.windowGrey.opacity(0.45)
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
            .nScreen()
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
                    .font(.footnote).foregroundStyle(NColor.windowGrey)
            }
        }
    }

    @ViewBuilder
    private func stateLine(_ state: ControlSendState) -> some View {
        if let label = state.label {
            Text(label).font(.footnote).foregroundStyle(NColor.windowGrey)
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
                    .font(.caption).foregroundStyle(NColor.windowGrey)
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
                    .font(.caption).foregroundStyle(NColor.windowGrey)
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
                    .font(.caption).foregroundStyle(NColor.windowGrey)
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
                    .font(.footnote).foregroundStyle(NColor.windowGrey)
            }
        }
        .buttonStyle(.plain)
    }
}
