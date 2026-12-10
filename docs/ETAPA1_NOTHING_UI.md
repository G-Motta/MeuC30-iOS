# Etapa 1 — Fundação visual Nothing UI (v0.3.0, build 11)

Referência: repositório `alzabirr/nothing-ui` (README + agent.md),
traduzido para SwiftUI nativo. Sem Flutter, sem fontes proprietárias
da Nothing, sem mudança de arquitetura ou de Bluetooth.

## O que foi feito

- `MeuC30/DesignSystem/NothingDesign.swift` (novo): tokens
  `NColor` (#000000, #FFFFFF, #B1B3B3, #DCD7D2, vermelho #C8102E
  só como acento pontual), `NSpace` (4–64), `NFont` (sistema +
  SF Mono para números/rótulos técnicos em caixa alta com tracking)
  e componentes reutilizáveis: `NSectionLabel`, `NSpecRow`,
  `NButton` (reto, preenchido ou contorno), `NChip`, `NListTile`,
  `NDivider` (hairline) e `NBatteryBar` (10 segmentos; vermelho
  só em nível baixo; sem leitura = segmentos vazios).
- Tema só escuro: `preferredColorScheme(.dark)`, tint branco,
  fundo preto nas telas e na tab bar. Sem azul padrão do iOS.
- Ícone do app: `MeuC30/Assets.xcassets/AppIcon.appiconset`
  (PNG 1024 gerado localmente: fundo preto, "C30" mono, ponto
  vermelho), ligado via `ASSETCATALOG_COMPILER_APPICON_NAME`
  no `project.yml`. Como a publicação pelo conector GitHub só
  aceita texto UTF-8, o PNG viaja em base64
  (`icon-1024.png.b64`). Correção pós-CI run #17 (IPA sem
  Assets.car/ícone): o slot do Contents.json estava inválido
  (iphone 1024x1024 @1x; o correto é single-size universal/ios)
  e a decodificação dependia só de pre-build script sem
  inputs/outputs. Agora `options.preGenCommand` decodifica o
  PNG antes da geração do projeto, o asset catalog entra
  explicitamente como resource no target e o script declara
  input/output com basedOnDependencyAnalysis: false.
- Tela Início reformulada: cabeçalho técnico "MEU C30" com ponto
  vermelho e estado da conexão, seção Conexão (firmware como
  spec row, botões retos, dispositivos como list tiles) e seção
  Bateria (esquerdo/direito/estojo com percentual mono grande,
  barra segmentada e estados honestos curtos: desatualizado com
  horário esmaecido, indisponível sem número). Removidos o aviso
  de ordem E/D (ordem confirmada no hardware em 2026-12-10:
  8306=esquerdo, 8307=direito) e o card "Recursos".
- ANC, EQ, Controles e diagnóstico: apenas legibilidade no tema
  escuro (fundo preto, cartões retos com borda hairline, badges
  mono, sem laranja/azul). O redesign dessas telas é Etapa 2/3.
  Multipoint permanece nesta etapa (remoção na Etapa 3).

## O que NÃO foi tocado

`MeuC30/Bluetooth/`, `MeuC30/Features/` e `MeuC30/Protocol/`
intactos: mesmos comandos, fila, confirmação por releitura e
estados. Subviews pequenas e tipos explícitos mantidos
(histórico de timeout de type-check); varredura por APIs iOS 17+
feita antes de publicar (deployment target iOS 16.0).

## Fica para as próximas etapas (com aprovação)

- Etapa 2: ANC (modos/cenas como chips retos, microcopy curta)
  e EQ (bandas/presets/aplicar no sistema visual, mantendo snap
  de 0,5 dB, ticks, valor numérico e o aviso de sem confirmação
  de leitura).
- Etapa 3: Controles e diagnóstico no padrão, remoção completa
  do dois aparelhos (UI + BLEManager + Controls + registro).
  Localização não existe no app e não será inventada.

Compilar/testar não prova funcionamento no fone: a validação
visual e funcional é no iPhone do usuário.
