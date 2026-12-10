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

struct BlockedNote: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "lock.fill")
            .font(.footnote)
            .foregroundStyle(NColor.windowGrey)
    }
}

/// Cabeçalho de tela no padrão Nothing: título mono + ponto vermelho.
struct ScreenHeader: View {
    let title: String
    var body: some View {
        VStack(alignment: .leading, spacing: NSpace.sm) {
            HStack(alignment: .firstTextBaseline, spacing: NSpace.sm) {
                Text(title.uppercased())
                    .font(NFont.mono(24, weight: .bold))
                    .tracking(2)
                Circle().fill(NColor.red).frame(width: 8, height: 8)
                Spacer()
            }
            NDivider()
        }
    }
}

/// Microcopy curta de envio; detalhe técnico só no diagnóstico.
func sendStatusText(mode: ANCModeSendState, scene: ControlSendState) -> String? {
    if mode.isInProgress || scene.isInProgress { return "Aplicando…" }
    if case .failed = mode { return "Falhou" }
    if case .failed = scene { return "Falhou" }
    return nil
}

func controlStatusText(_ state: ControlSendState) -> String? {
    if state.isInProgress { return "Aplicando…" }
    if case .failed = state { return "Falhou" }
    return nil
}

// MARK: - Início (Etapa 1 Nothing UI; limpeza na v0.3.1)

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
                Text("NOTHING X")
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
            Text(connectionText.uppercased())
                .font(NFont.label(11)).tracking(1.5)
                .foregroundStyle(NColor.windowGrey)
            Spacer()
        }
    }

    /// Estado em microcopy curta; códigos/nomes técnicos só no diagnóstico.
    private var connectionText: String {
        switch ble.connectionState {
        case .idle: return "Desconectado"
        case .scanning: return "Procurando…"
        case .connecting, .discovering, .configuringNotifications:
            return "Conectando…"
        case .ready: return "Conectado"
        case .failed: return "Falhou"
        }
    }

    private var connectionSection: some View {
        VStack(alignment: .leading, spacing: NSpace.md) {
            NSectionLabel(text: "Conexão")
            firmwareRow
            connectionActions
            if !ble.isReady {
                ForEach(ble.devices) { device in
                    deviceTile(device)
                    NDivider()
                }
            }
        }
    }

    @ViewBuilder
    private var firmwareRow: some View {
        if let version = firmwareVersion {
            NSpecRow(label: "Firmware", value: version)
        }
    }

    /// Só a versão curta (ex.: "v0.7.5"); a string completa do
    /// firmware fica no diagnóstico escondido.
    private var firmwareVersion: String? {
        guard let firmware = ble.observed[0x8309],
              let text = ReadOnlyState.firmwareText(payload: firmware.payload),
              let range = text.range(of: "_v") else { return nil }
        return "v" + text[range.upperBound...]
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
        // Alvo conhecido ganha nome amigável; sem subtítulo técnico.
        NListTile(title: device.name == "SP1076A" ? "C30" : device.name) {
            ble.connect(to: device)
        }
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

// MARK: - ANC (Etapa 2 Nothing UI, v0.3.1)

struct ANCView: View {
    @EnvironmentObject private var ble: BLEManager

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NSpace.xl) {
                    ScreenHeader(title: "ANC")
                    modeSection
                    sceneSection
                    statusLine
                }
                .padding(.horizontal, NSpace.margin)
                .padding(.vertical, NSpace.xl)
            }
            .navigationBarHidden(true)
            .nScreen()
        }
    }

    private var currentMode: ANCMode? {
        ble.observed[0x8310].flatMap { ANCMode.fromReplyPayload($0.payload) }
    }

    private var modeSection: some View {
        VStack(alignment: .leading, spacing: NSpace.md) {
            NSectionLabel(text: "Modo")
            HStack(spacing: NSpace.sm) {
                ForEach(ANCMode.allCases, id: \.rawValue) { mode in
                    NChip(title: mode.label,
                          isSelected: mode == currentMode,
                          expanded: true) {
                        ble.setANCMode(mode)
                    }
                    .disabled(!ble.canSetANCMode)
                }
            }
        }
    }

    /// Cenas com nome. Mapeamento sustentado pelo print do app
    /// oficial (Interno/Externo/Trânsito/Adaptativo, Trânsito
    /// selecionado) com a cena ativa correspondente no Meu C30;
    /// a confirmar por diferencial — ver docs/ETAPA2_NOTHING_UI.md.
    /// Adaptativo não envia: o envio dessa cena nunca foi testado.
    private struct SceneOption: Identifiable {
        let code: UInt8
        let name: String
        let sendable: Bool
        var id: UInt8 { code }
    }

    private static let sceneOptions: [SceneOption] = [
        SceneOption(code: 0x12, name: "Interno", sendable: true),
        SceneOption(code: 0x13, name: "Externo", sendable: true),
        SceneOption(code: 0x14, name: "Trânsito", sendable: true),
        SceneOption(code: 0x11, name: "Adaptativo", sendable: false),
    ]

    private var observedScenes: [ReadOnlyState.ANCScene] {
        guard let observed = ble.observed[0x8324],
              let scenes = ReadOnlyState.ancScenes(payload: observed.payload)
        else { return [] }
        return scenes
    }

    private var sceneSection: some View {
        VStack(alignment: .leading, spacing: NSpace.md) {
            NSectionLabel(text: "Cena")
            sceneRow(Array(Self.sceneOptions.prefix(2)))
            sceneRow(Array(Self.sceneOptions.suffix(2)))
        }
    }

    private func sceneRow(_ options: [SceneOption]) -> some View {
        HStack(spacing: NSpace.sm) {
            ForEach(options) { option in
                sceneChip(option)
            }
        }
    }

    private func sceneChip(_ option: SceneOption) -> some View {
        let scene = observedScenes.first { $0.code == option.code }
        return NChip(title: option.name,
                     isSelected: scene?.isActive == true,
                     expanded: true) {
            ble.setANCScene(code: option.code)
        }
        .disabled(!option.sendable || scene == nil || !ble.canSendControl)
    }

    @ViewBuilder
    private var statusLine: some View {
        if let text = sendStatusText(mode: ble.ancModeSendState,
                                      scene: ble.ancSceneSendState) {
            Text(text.uppercased())
                .font(NFont.label(11)).tracking(1.5)
                .foregroundStyle(NColor.windowGrey)
        } else if !ble.isReady {
            Text("DESCONECTADO")
                .font(NFont.label(11)).tracking(1.5)
                .foregroundStyle(NColor.windowGrey)
        } else if !ble.firmwareS22ConfirmedThisSession {
            Text("AGUARDANDO…")
                .font(NFont.label(11)).tracking(1.5)
                .foregroundStyle(NColor.windowGrey)
        }
    }
}

// MARK: - EQ (Etapa 2 Nothing UI, v0.3.1)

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
                VStack(alignment: .leading, spacing: NSpace.xl) {
                    ScreenHeader(title: "EQ")
                    presetSection
                    bandSection
                    eqActions
                    statusLine
                }
                .padding(.horizontal, NSpace.margin)
                .padding(.vertical, NSpace.xl)
            }
            .navigationBarHidden(true)
            .nScreen()
        }
    }

    /// Curva atual é a última enviada por completo?
    private var currentCurveWasSent: Bool {
        ble.eqSendState.sentOffsets == EQModel.clamped(appState.eqOffsets)
    }

    private var presetSection: some View {
        VStack(alignment: .leading, spacing: NSpace.md) {
            NSectionLabel(text: "Preset")
            HStack(spacing: NSpace.sm) {
                ForEach(EQModel.presets, id: \.name) { preset in
                    NChip(title: preset.name,
                          isSelected: isPresetSelected(preset.name),
                          expanded: true) {
                        appState.applyPresetLocally(name: preset.name,
                                                    offsets: preset.offsets)
                    }
                }
            }
        }
    }

    private func isPresetSelected(_ name: String) -> Bool {
        appState.eqPresetName == name
    }

    private var bandSection: some View {
        VStack(alignment: .leading, spacing: NSpace.md) {
            NSectionLabel(text: "Bandas")
            activeBandHeader
            bandRows
            scaleLabels
        }
    }

    @ViewBuilder
    private var activeBandHeader: some View {
        if let activeBandID,
           let band = EQModel.bands.first(where: { $0.id == activeBandID }) {
            ActiveBandHeader(band: band, valueDB: appState.eqOffsets[band.id])
        }
    }

    private var bandRows: some View {
        VStack(spacing: NSpace.md) {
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
            Text("-6").font(NFont.mono(10)).foregroundStyle(NColor.windowGrey)
            Spacer()
            Text("0").font(NFont.mono(10, weight: .bold))
            Spacer()
            Text("+6").font(NFont.mono(10)).foregroundStyle(NColor.windowGrey)
        }
        .padding(.horizontal, 52)
    }

    private var eqActions: some View {
        HStack(spacing: NSpace.sm) {
            NButton(title: "Restaurar") { appState.resetEQLocally() }
            NButton(title: "Aplicar", filled: true) {
                ble.applyEQ(offsets: appState.eqOffsets)
            }
            .disabled(!ble.canApplyEQ)
        }
    }

    @ViewBuilder
    private var statusLine: some View {
        if let text = statusText {
            Text(text.uppercased())
                .font(NFont.label(11)).tracking(1.5)
                .foregroundStyle(NColor.windowGrey)
        }
    }

    /// Microcopy curta e honesta: sem leitura de EQ, o máximo é
    /// "Enviado" — nunca "confirmado".
    private var statusText: String? {
        switch ble.eqSendState {
        case .sending:
            return "Aplicando…"
        case .failed:
            return "Falhou"
        case .sent:
            return currentCurveWasSent ? "Enviado" : "Alterado"
        case .idle:
            if appState.eqHasLocalChanges { return "Alterado" }
            return ble.isReady ? nil : "Desconectado"
        }
    }
}

struct ActiveBandHeader: View {
    let band: EQBand
    let valueDB: Double

    var body: some View {
        let formatted: String = EQModel.formattedDB(valueDB)
        HStack(alignment: .firstTextBaseline, spacing: NSpace.sm) {
            Text(band.label)
                .font(NFont.mono(15, weight: .bold))
                .foregroundStyle(NColor.windowGrey)
            Text(formatted)
                .font(NFont.mono(32, weight: .bold))
            Spacer()
        }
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
            ? NFont.mono(12, weight: .bold)
            : NFont.mono(12)
        let background: Color = isActive ? NColor.faint : Color.clear
        HStack(spacing: NSpace.sm) {
            Text(band.label)
                .font(labelFont)
                .foregroundStyle(isActive ? NColor.white : NColor.windowGrey)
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
        .tint(NColor.white)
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

// MARK: - Controles (redesign na Etapa 3; diagnóstico escondido aqui)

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
                Text(ble.isReady ? "Aguardando…" : "Desconectado")
                    .font(.footnote).foregroundStyle(NColor.windowGrey)
            }
        }
    }

    @ViewBuilder
    private func stateLine(_ state: ControlSendState) -> some View {
        if let text = controlStatusText(state) {
            Text(text).font(.footnote).foregroundStyle(NColor.windowGrey)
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
                if observedBool(0x8312) == nil {
                    Text("Indisponível")
                        .font(.caption).foregroundStyle(NColor.windowGrey)
                }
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
                Text("Pode desconectar o fone.")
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
        observedBool(0x8364).map { $0 ? "Ligado" : "Desligado" } ?? "Indisponível"
    }

    private var diagnosticsLink: some View {
        NavigationLink {
            DiagnosticsView()
        } label: {
            Card(title: "Diagnóstico (avançado)", icon: "stethoscope") {
                EmptyView()
            }
        }
        .buttonStyle(.plain)
    }
}
