import SwiftUI

// Sistema visual do Meu C30 (Etapas 1–2 da reformulação Nothing UI,
// v0.3.0–v0.3.1): tradução das diretrizes do repositório de referência
// (alzabirr/nothing-ui) para SwiftUI nativo. Preto/branco/cinzas,
// vermelho só como acento pontual, cantos retos, divisórias finas,
// tipografia do sistema com mono para números e rótulos técnicos.
// Fontes proprietárias da Nothing não são usadas.

enum NColor {
    static let black = Color(red: 0, green: 0, blue: 0)                 // #000000
    static let white = Color(red: 1, green: 1, blue: 1)                 // #FFFFFF
    static let windowGrey = Color(red: 0.694, green: 0.702, blue: 0.702) // #B1B3B3
    static let nGrey = Color(red: 0.863, green: 0.843, blue: 0.824)      // #DCD7D2
    static let red = Color(red: 0.784, green: 0.063, blue: 0.180)        // #C8102E
    static let green = Color(red: 0.133, green: 0.773, blue: 0.369)      // bateria 70–100
    static let yellow = Color(red: 1, green: 0.780, blue: 0)             // #FFC700, bateria 20–69
    static let divider = Color.white.opacity(0.18)
    static let faint = Color.white.opacity(0.08)
    /// Superfície de seção (v0.6.0): cinza bem escuro sobre o
    /// preto, profundidade sutil sem sair da identidade.
    static let surface = Color(red: 0.078, green: 0.078, blue: 0.078) // #141414
}

enum NSpace {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let huge: CGFloat = 48
    static let margin: CGFloat = 20
}

enum NFont {
    static func label(_ size: CGFloat = 11) -> Font {
        .system(size: size, weight: .medium, design: .monospaced)
    }
    static func mono(_ size: CGFloat = 15, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
    static func headline(_ size: CGFloat = 40) -> Font {
        .system(size: size, weight: .bold, design: .default)
    }
    static func body(_ size: CGFloat = 16) -> Font {
        .system(size: size, weight: .regular, design: .default)
    }
}

/// Fundo padrão das telas: preto, texto branco.
struct NScreenBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(NColor.black.ignoresSafeArea())
            .foregroundStyle(NColor.white)
    }
}

extension View {
    func nScreen() -> some View { modifier(NScreenBackground()) }
}

struct NDivider: View {
    var body: some View {
        Rectangle().fill(NColor.divider).frame(height: 0.5)
    }
}

/// Rótulo de seção: mono, caixa alta, tracking largo, com
/// divisória e SF Symbol opcional (v0.6.0).
struct NSectionLabel: View {
    let text: String
    var icon: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: NSpace.sm) {
            HStack(spacing: NSpace.sm) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(NColor.windowGrey)
                }
                Text(text.uppercased())
                    .font(NFont.label())
                    .tracking(2)
                    .foregroundStyle(NColor.windowGrey)
            }
            NDivider()
        }
    }
}

/// Cartão de seção (v0.6.0): superfície cinza bem escura com
/// cantos levemente arredondados, no espírito Apple, mantendo
/// preto/branco/vermelho e o conteúdo intacto.
struct NSectionCard<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(NSpace.lg)
            .background(NColor.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(NColor.divider, lineWidth: 0.5))
    }
}

/// Linha técnica rótulo/valor.
struct NSpecRow: View {
    let label: String
    let value: String
    var valueColor: Color = NColor.white

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label.uppercased())
                .font(NFont.label())
                .tracking(1.5)
                .foregroundStyle(NColor.windowGrey)
            Spacer()
            Text(value)
                .font(NFont.mono(14))
                .foregroundStyle(valueColor)
        }
    }
}

/// Botão reto: preenchido (branco/preto) ou contorno.
struct NButton: View {
    let title: String
    var filled: Bool = false
    var destructive: Bool = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let foreground: Color = filled ? NColor.black
            : (destructive ? NColor.red : NColor.white)
        let background: Color = filled ? NColor.white : Color.clear
        let border: Color = filled ? NColor.white
            : (destructive ? NColor.red.opacity(0.6) : NColor.windowGrey.opacity(0.6))
        Button(action: action) {
            Text(title.uppercased())
                .font(NFont.label(12))
                .tracking(1.5)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(foreground)
                .frame(maxWidth: .infinity)
                .padding(.vertical, NSpace.md)
                .background(background)
                .overlay(Rectangle().stroke(border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.35)
    }
}

/// Chip selecionável de cantos retos (modos, cenas, presets).
/// Selecionado = fundo branco, texto preto (contraste sempre legível).
struct NChip: View {
    let title: String
    let isSelected: Bool
    var expanded: Bool = false
    /// Uma linha só, encolhendo a fonte em vez de quebrar a
    /// palavra (v0.6.1: "Transparency" nos chips de modo).
    /// Presets/cenas seguem com até 2 linhas.
    var singleLine: Bool = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let foreground: Color = isSelected ? NColor.black : NColor.white
        let background: Color = isSelected ? NColor.white : Color.clear
        let border: Color = isSelected ? NColor.white : NColor.windowGrey.opacity(0.6)
        Button(action: action) {
            Text(title)
                .font(NFont.mono(singleLine ? 12 : 13,
                                 weight: isSelected ? .bold : .regular))
                .foregroundStyle(foreground)
                .lineLimit(singleLine ? 1 : 2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(singleLine ? 0.55 : 0.9)
                .frame(maxWidth: expanded ? .infinity : nil,
                       minHeight: expanded ? 48 : nil)
                .padding(.horizontal, singleLine ? NSpace.xs : NSpace.sm)
                .background(background)
                .overlay(Rectangle().stroke(border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.35)
        .animation(.easeInOut(duration: 0.2), value: isSelected)
    }
}

/// Linha de lista tocável com título, detalhe opcional e chevron.
struct NListTile: View {
    let title: String
    var detail: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: NSpace.md) {
                VStack(alignment: .leading, spacing: NSpace.xs) {
                    Text(title).font(NFont.body(16)).foregroundStyle(NColor.white)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(NFont.mono(11))
                            .foregroundStyle(NColor.windowGrey)
                    }
                }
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

/// Barra de bateria contínua estilo Apple (v0.6.1): cápsula
/// arredondada com preenchimento proporcional ao percentual,
/// substituindo os 10 segmentos. Percentual nil = sem leitura
/// confiável: barra vazia, nenhum número inventado. Cor por
/// faixa oficial (v0.5.0): verde 70–100, amarelo 20–69,
/// vermelho abaixo de 20 (BatteryLevelBand).
struct NBatteryBar: View {
    let percent: Int?
    var dimmed: Bool = false

    private var bandColor: Color {
        switch BatteryLevelBand.forPercent(percent) {
        case .green: return NColor.green
        case .yellow: return NColor.yellow
        case .red: return NColor.red
        case nil: return Color.clear
        }
    }

    var body: some View {
        GeometryReader { geo in
            let fraction = BatteryBarFill.fraction(percent: percent)
            ZStack(alignment: .leading) {
                Capsule().fill(NColor.faint)
                if fraction > 0 {
                    Capsule()
                        .fill(bandColor)
                        .frame(width: max(geo.size.height,
                                          geo.size.width * fraction))
                }
            }
        }
        .frame(height: 10)
        .opacity(dimmed ? 0.45 : 1)
        .animation(.easeInOut(duration: 0.35), value: percent)
        .accessibilityHidden(true)
    }
}
