import SwiftUI
import UIKit

// Nota de manutenção (v0.2.4): as telas abaixo são quebradas em subviews
// pequenas de propósito. Expressões SwiftUI grandes num único `body`
// estouraram o tempo de type-check do compilador no CI (run #7,
// "unable to type-check this expression in reasonable time" em ANCView e
// EqualizerView). Manter cada subview curta e com tipos explícitos onde
// houver condicional de cor/fonte.

/// Página única rolável estilo oficial (v0.5.0, correção do
/// Gabriel): topo com modelo, fones, bateria, modos, Equalizer
/// expansível e controles na mesma rolagem. Sem abas e sem
/// seletor. Itens fora do projeto (dual-device, game, fit test,
/// find, drainage, movie, user guide, firmware update, reset)
/// não existem aqui.
struct HomeView: View {
    var body: some View {
        StartView()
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
        .background(NColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16)
            .stroke(NColor.divider, lineWidth: 0.5))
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
                    .font(NFont.headline(24))
                    .tracking(1)
                Circle().fill(NColor.red).frame(width: 8, height: 8)
                Spacer()
            }
            NDivider()
        }
    }
}

/// Microcopy curta de envio; detalhe técnico só no diagnóstico.
func sendStatusText(mode: ANCModeSendState, scene: ControlSendState) -> String? {
    if mode.isInProgress || scene.isInProgress { return "Applying…" }
    if case .failed = mode { return "Failed" }
    if case .failed = scene { return "Failed" }
    return nil
}

func controlStatusText(_ state: ControlSendState) -> String? {
    if state.isInProgress { return "Applying…" }
    if case .failed = state { return "Failed" }
    return nil
}

// MARK: - Início (Etapa 1 Nothing UI; limpeza na v0.3.1)

struct StartView: View {
    @EnvironmentObject private var ble: BLEManager
    @State private var eqExpanded = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NSpace.xl) {
                    header
                    if DisplayVisibility.showsConnectedContent(isReady: ble.isReady) {
                        connectedContent
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    }
                    connectionSection
                    if !ble.isReady {
                        diagnosticsLink
                    }
                }
                .padding(.horizontal, NSpace.margin)
                .padding(.vertical, NSpace.xl)
                .animation(.easeInOut(duration: 0.35), value: ble.isReady)
            }
            // Pull-to-refresh (v0.6.2): puxar para baixo relê
            // bateria/estados se conectado, ou procura/reconecta
            // se desconectado. O spinner só encerra quando a
            // releitura/conexão assenta (ver BLEManager).
            .refreshable {
                await ble.pullToRefresh()
            }
            .tint(NColor.white)
            .navigationBarHidden(true)
            .nScreen()
            // Fundo preto fixo sob a barra de status: o conteúdo rolável
            // não passa mais por trás da hora/Wi-Fi/bateria.
            .safeAreaInset(edge: .top, spacing: 0) {
                Color.clear.frame(height: 0).background(NColor.black)
            }
        }
    }

    /// Conteúdo do fone na página única, só após conexão BLE real
    /// confirmada (ready/notify): hero, bateria, modos (+SCENE só
    /// no ANC), Equalizer expansível e controles. Desconectado,
    /// nada disto aparece — nenhum valor antigo como atual.
    private var connectedContent: some View {
        VStack(alignment: .leading, spacing: NSpace.xl) {
            EarbudsHero()
            batterySection
            ANCView()
            equalizerItem
            ControlsView()
        }
    }

    /// Equalizer como item da lista que expande na própria página
    /// (como no oficial). Expandir/recolher não envia BLE.
    private var equalizerItem: some View {
        NSectionCard {
        VStack(alignment: .leading, spacing: NSpace.md) {
            Button {
                withAnimation(.easeInOut(duration: 0.25)) {
                    eqExpanded.toggle()
                }
            } label: {
                HStack(spacing: NSpace.md) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(NColor.windowGrey)
                    Text("Equalizer").font(NFont.body(16))
                    Spacer()
                    Image(systemName: eqExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(NColor.windowGrey)
                }
                .padding(.vertical, NSpace.md)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if eqExpanded {
                EqualizerView()
                    .transition(.opacity)
            }
        }
        }
    }

    private var diagnosticsLink: some View {
        NavigationLink {
            DiagnosticsView()
        } label: {
            HStack(spacing: NSpace.md) {
                Image(systemName: "wrench.and.screwdriver")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(NColor.windowGrey)
                Text("DIAGNOSTICS")
                    .font(NFont.label(12)).tracking(1.5)
                    .foregroundStyle(NColor.windowGrey)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(NColor.windowGrey)
            }
            .padding(.vertical, NSpace.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: NSpace.sm) {
            HStack(alignment: .firstTextBaseline, spacing: NSpace.sm) {
                Text("SOUNDPEATS+")
                    .font(NFont.headline(24))
                    .tracking(1)
                Circle().fill(NColor.red).frame(width: 8, height: 8)
                Spacer()
                if DisplayVisibility.showsModel(isReady: ble.isReady) {
                    Text("C30")
                        .font(NFont.label(12)).tracking(2)
                        .foregroundStyle(NColor.windowGrey)
                        .transition(.opacity)
                }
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
        case .idle: return "Disconnected"
        case .scanning: return "Searching…"
        case .connecting, .discovering, .configuringNotifications:
            return "Connecting…"
        case .ready: return "Connected"
        case .failed: return "Failed"
        }
    }

    private var connectionSection: some View {
        VStack(alignment: .leading, spacing: NSpace.md) {
            NSectionLabel(text: "Connection")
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
        if ble.isReady, let version = firmwareVersion {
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
            NButton(title: "Disconnect", destructive: true) { ble.disconnect() }
        } else if case .scanning = ble.connectionState {
            NButton(title: "Cancel search") { ble.stopScan() }
        } else {
            NButton(title: "Find my earbuds", filled: true) { ble.startScan() }
        }
    }

    private func deviceTile(_ device: DiscoveredDevice) -> some View {
        // Alvo conhecido ganha nome amigável; sem subtítulo técnico.
        NListTile(title: device.name == "SP1076A" ? "C30" : device.name) {
            ble.connect(to: device)
        }
    }

    private var batterySection: some View {
        NSectionCard {
            VStack(alignment: .leading, spacing: NSpace.lg) {
                NSectionLabel(text: "Battery", icon: "battery.100")
                BatteryRow(component: .left)
                BatteryRow(component: .right)
                BatteryRow(component: .case_)
            }
        }
    }
}


/// Hero da tela inicial: foto dos fones do Gabriel em PNG
/// transparente, flutuando direto sobre o fundo preto. Só é
/// renderizado após conexão BLE real confirmada (v0.5.0); a
/// transição suave de aparecer/desaparecer fica no StartView.
struct EarbudsHero: View {
    var body: some View {
        Image("EarbudsHero")
            .resizable()
            .scaledToFit()
            .frame(maxHeight: 300)
            .frame(maxWidth: .infinity)
            .frame(height: 320)
            .accessibilityHidden(true)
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
                    .contentTransition(.numericText())
                    .animation(.easeInOut(duration: 0.35), value: percent)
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
        Text("UNAVAILABLE")
            .font(NFont.label(11)).tracking(1.5)
            .foregroundStyle(NColor.windowGrey)
    }

    private func accessibilityText(_ reading: BatteryReading) -> String {
        switch reading.availability {
        case .confirmed:
            return "\(component.label): \(reading.percent.map { "\($0) percent" } ?? "unavailable")"
        case .stale:
            return "\(component.label): last reading \(reading.percent.map { "\($0) percent" } ?? "unavailable")"
        case .unknown, .unavailable:
            return "\(component.label): unavailable"
        }
    }
}

// MARK: - ANC (Etapa 2 Nothing UI, v0.3.1)

struct ANCView: View {
    @EnvironmentObject private var ble: BLEManager

    var body: some View {
        NSectionCard {
            VStack(alignment: .leading, spacing: NSpace.xl) {
                modeSection
                if DisplayVisibility.showsScene(mode: currentMode) {
                    sceneSection
                        .transition(.opacity)
                }
                statusLine
            }
        }
        .animation(.easeInOut(duration: 0.25), value: currentMode)
    }

    private var currentMode: ANCMode? {
        ble.observed[0x8310].flatMap { ANCMode.fromReplyPayload($0.payload) }
    }

    private var modeSection: some View {
        VStack(alignment: .leading, spacing: NSpace.md) {
            NSectionLabel(text: "Mode", icon: "waveform")
            HStack(spacing: NSpace.sm) {
                ForEach([ANCMode.normal, .transparency, .anc], id: \.rawValue) { mode in
                    NChip(title: mode.label,
                          isSelected: mode == currentMode,
                          expanded: true,
                          singleLine: true) {
                        ble.setANCMode(mode)
                    }
                    .disabled(!ble.canSetANCMode)
                }
            }
        }
    }

    /// Cenas com nome (12 Indoor, 13 Outdoor, 14 Traffic,
    /// 11 Adaptive). Adaptive liberado na v0.4.0 após diferencial
    /// confirmado neste aparelho (2026-12-10).
    private struct SceneOption: Identifiable {
        let code: UInt8
        let name: String
        let sendable: Bool
        var id: UInt8 { code }
    }

    private static let sceneOptions: [SceneOption] = [
        SceneOption(code: 0x12, name: "Indoor", sendable: true),
        SceneOption(code: 0x13, name: "Outdoor", sendable: true),
        SceneOption(code: 0x14, name: "Traffic", sendable: true),
        SceneOption(code: 0x11, name: "Adaptive", sendable: true),
    ]

    private var observedScenes: [ReadOnlyState.ANCScene] {
        guard let observed = ble.observed[0x8324],
              let scenes = ReadOnlyState.ancScenes(payload: observed.payload)
        else { return [] }
        return scenes
    }

    private var sceneSection: some View {
        VStack(alignment: .leading, spacing: NSpace.md) {
            NSectionLabel(text: "Scene", icon: "square.grid.2x2")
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
            Text("DISCONNECTED")
                .font(NFont.label(11)).tracking(1.5)
                .foregroundStyle(NColor.windowGrey)
        } else if !ble.firmwareS22ConfirmedThisSession {
            Text("WAITING…")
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
        VStack(alignment: .leading, spacing: NSpace.xl) {
            presetSection
            bandSection
            eqActions
            statusLine
        }
    }

    /// Curva atual é a última enviada por completo?
    private var currentCurveWasSent: Bool {
        ble.eqSendState.sentPresetName == appState.eqPresetName
            && ble.eqSendState.sentOffsets == EQModel.clamped(appState.eqOffsets)
    }

    /// 12 presets oficiais em linhas de 3 chips.
    private var presetSection: some View {
        VStack(alignment: .leading, spacing: NSpace.md) {
            NSectionLabel(text: "Preset", icon: "music.note.list")
            ForEach(0..<4, id: \.self) { row in
                presetRow(row)
            }
        }
    }

    private func presetRow(_ row: Int) -> some View {
        HStack(spacing: NSpace.sm) {
            ForEach(Array(EQModel.presets[row * 3..<(row * 3 + 3)])) { preset in
                NChip(title: preset.name,
                      isSelected: appState.isPresetSelected(preset.name),
                      expanded: true) {
                    appState.applyPresetLocally(name: preset.name)
                }
            }
        }
    }

    private var bandSection: some View {
        VStack(alignment: .leading, spacing: NSpace.md) {
            NSectionLabel(text: "Bands")
            EQCurveGraph(preset: appState.eqPreset,
                         offsets: appState.eqOffsets)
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
        .padding(.leading, 64)
        .padding(.trailing, 52)
    }

    private var eqActions: some View {
        HStack(spacing: NSpace.sm) {
            NButton(title: "Restore") { appState.resetEQLocally() }
            NButton(title: "Apply", filled: true) {
                ble.applyEQ(presetName: appState.eqPresetName, offsets: appState.eqOffsets)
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
            return "Applying…"
        case .failed:
            return "Failed"
        case .sent:
            return currentCurveWasSent ? "Sent" : "Edited"
        case .idle:
            if appState.eqHasLocalChanges { return "Edited" }
            return ble.isReady ? nil : "Disconnected"
        }
    }
}

struct ActiveBandHeader: View {
    let band: EQBand
    let valueDB: Double

    var body: some View {
        let formatted: String = EQModel.formattedDB(valueDB)
        HStack(alignment: .firstTextBaseline, spacing: NSpace.sm) {
            Text(band.displayLabel)
                .font(NFont.mono(15, weight: .bold))
                .foregroundStyle(NColor.windowGrey)
            Text(formatted)
                .font(NFont.mono(32, weight: .bold))
            Spacer()
        }
        .accessibilityLabel("Band \(band.displayLabel), \(formatted)")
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
            Text(band.displayLabel)
                .font(labelFont)
                .foregroundStyle(isActive ? NColor.white : NColor.windowGrey)
                .lineLimit(1)
                .frame(width: 56, alignment: .trailing)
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
        CenteredSlider(
            value: value,
            range: EQModel.offsetRange,
            step: EQModel.stepDB,
            onChange: onChange,
            onEditing: onEditing
        )
    }
}

/// Slider que preenche a partir do zero (centro) até a bolinha,
/// em vez de preencher da esquerda. O valor bruto vai para
/// `onChange`; quem chama quantiza (EQModel.snapped) e dá o haptic.
struct CenteredSlider: View {
    let value: Double
    let range: ClosedRange<Double>
    let step: Double
    let onChange: (Double) -> Void
    let onEditing: (Bool) -> Void

    @State private var isDragging = false
    private let knob: CGFloat = 28
    private let track: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let usable = max(w - knob, 1)
            let span = range.upperBound - range.lowerBound
            let fraction = (value - range.lowerBound) / span
            let x = knob / 2 + CGFloat(fraction) * usable
            let mid = w / 2
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(NColor.windowGrey.opacity(0.3))
                    .frame(height: track)
                Rectangle()
                    .fill(NColor.white)
                    .frame(width: abs(x - mid), height: track)
                    .offset(x: min(x, mid))
                Circle()
                    .fill(NColor.white)
                    .frame(width: knob, height: knob)
                    .offset(x: x - knob / 2)
            }
            .frame(height: knob)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        if !isDragging {
                            isDragging = true
                            onEditing(true)
                        }
                        let p = min(max((g.location.x - knob / 2) / usable, 0), 1)
                        onChange(range.lowerBound + Double(p) * span)
                    }
                    .onEnded { _ in
                        isDragging = false
                        onEditing(false)
                    }
            )
        }
        .frame(height: knob)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(EQModel.formattedDB(value))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onChange(value + step)
            case .decrement: onChange(value - step)
            @unknown default: break
            }
        }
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

// MARK: - Controls (Etapa 3 Nothing UI, v0.3.2)

struct ControlsView: View {
    @EnvironmentObject private var ble: BLEManager
    @State private var promptVolumeDraft: Double = 45

    var body: some View {
        VStack(alignment: .leading, spacing: NSpace.xl) {
            NSectionCard { touchSection }
            NSectionCard { promptVolumeSection }
            NSectionCard { adaptiveSection }
            NSectionCard { gesturesSection }
            statusLine
            diagnosticsLink
        }
        .onAppear { syncPromptVolumeDraft() }
        .onChange(of: ble.observed[0x8319]?.payload) { _ in syncPromptVolumeDraft() }
    }

    private func syncPromptVolumeDraft() {
        if let observed = ble.observed[0x8319],
           let percent = ReadOnlyState.percent(payload: observed.payload) {
            promptVolumeDraft = Double(percent)
        }
    }

    private func observedBool(_ reply: UInt16) -> Bool? {
        guard let observed = ble.observed[reply], observed.payload.count == 2,
              observed.payload[1] <= 1 else { return nil }
        return observed.payload[1] == 1
    }

    @ViewBuilder
    private func stateLine(_ state: ControlSendState) -> some View {
        if let text = controlStatusText(state) {
            Text(text.uppercased())
                .font(NFont.label(11)).tracking(1.5)
                .foregroundStyle(NColor.windowGrey)
        }
    }

    private var touchSection: some View {
        VStack(alignment: .leading, spacing: NSpace.md) {
            NSectionLabel(text: "Touch", icon: "hand.tap")
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: NSpace.xs) {
                    Text("Disable touch control")
                        .font(NFont.body(16))
                    if observedBool(0x8312) == nil {
                        Text("UNAVAILABLE")
                            .font(NFont.label(10)).tracking(1.5)
                            .foregroundStyle(NColor.windowGrey)
                    }
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { observedBool(0x8312) ?? false },
                    set: { ble.setTouchDisable(on: $0) }))
                    .labelsHidden()
                    .tint(NColor.white)
                    .disabled(!ble.canSendControl || observedBool(0x8312) == nil)
            }
            stateLine(ble.touchSendState)
        }
    }

    private var promptVolumeSection: some View {
        VStack(alignment: .leading, spacing: NSpace.md) {
            NSectionLabel(text: "Prompt volume", icon: "speaker.wave.2")
            HStack(alignment: .firstTextBaseline) {
                Text("Voice prompt volume")
                    .font(NFont.body(16))
                Spacer()
                Text("\(Int(promptVolumeDraft))")
                    .font(NFont.mono(20, weight: .bold))
            }
            Slider(value: $promptVolumeDraft, in: 0...100, step: 1)
                .tint(NColor.white)
                .disabled(!ble.canSendControl)
            NButton(title: "Apply", filled: true) {
                ble.setPromptVolume(Int(promptVolumeDraft))
            }
            .disabled(!ble.canSendControl)
            stateLine(ble.promptVolumeSendState)
        }
    }

    /// ANC adaptativo liberado na v0.4.0 (diferencial confirmado).
    private var adaptiveSection: some View {
        VStack(alignment: .leading, spacing: NSpace.md) {
            NSectionLabel(text: "Adaptive ANC", icon: "ear")
            HStack(alignment: .center) {
                Text(adaptiveStateText)
                    .font(NFont.body(16))
                    .foregroundStyle(NColor.windowGrey)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { observedBool(0x8364) ?? false },
                    set: { ble.setAdaptiveEnabled(on: $0) }))
                    .labelsHidden()
                    .tint(NColor.white)
                    .disabled(!ble.canSendControl || observedBool(0x8364) == nil)
            }
            stateLine(ble.ancSceneSendState)
        }
    }

    /// Gestos atuais (somente leitura, v0.4.0): mapeamento lido do
    /// fone, sem códigos crus. Sem leitura, "Unavailable".
    private var gesturesSection: some View {
        VStack(alignment: .leading, spacing: NSpace.md) {
            NSectionLabel(text: "Gestures", icon: "hand.point.up.left")
            if let gestures = observedGestures {
                ForEach(gestures) { gesture in
                    GestureRow(gesture: gesture)
                }
            } else {
                Text("UNAVAILABLE")
                    .font(NFont.label(10)).tracking(1.5)
                    .foregroundStyle(NColor.windowGrey)
            }
        }
    }

    private var observedGestures: [ReadOnlyState.GestureMapping]? {
        guard let observed = ble.observed[0x83AA] else { return nil }
        return ReadOnlyState.customKeys(payload: observed.payload)
    }

    private var adaptiveStateText: String {
        observedBool(0x8364).map { $0 ? "On" : "Off" } ?? "Unavailable"
    }

    @ViewBuilder
    private var statusLine: some View {
        if !ble.canSendControl {
            Text(ble.isReady ? "WAITING…" : "DISCONNECTED")
                .font(NFont.label(11)).tracking(1.5)
                .foregroundStyle(NColor.windowGrey)
        }
    }

    private var diagnosticsLink: some View {
        NavigationLink {
            DiagnosticsView()
        } label: {
            HStack(spacing: NSpace.md) {
                Image(systemName: "wrench.and.screwdriver")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(NColor.windowGrey)
                Text("DIAGNOSTICS")
                    .font(NFont.label(12)).tracking(1.5)
                    .foregroundStyle(NColor.windowGrey)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(NColor.windowGrey)
            }
            .padding(.vertical, NSpace.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}


struct GestureRow: View {
    let gesture: ReadOnlyState.GestureMapping

    var body: some View {
        HStack(alignment: .center) {
            Text(gesture.gestureLabel)
                .font(NFont.body(16))
            Spacer()
            Text(gesture.actionLabel)
                .font(NFont.body(16))
                .foregroundStyle(NColor.windowGrey)
        }
    }
}
