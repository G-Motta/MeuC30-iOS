# Etapa 3 Nothing UI — Nothing X v0.3.2 (build 13)

Etapa final da reformulação, aprovada pelo Gabriel em 2026-12-10.
Base v0.3.1 (commit 4c518cc), backup intacto em
`backup/MeuC30-v0.3.1-original`.

## Hero na tela inicial

- Foto dos fones enviada pelo Gabriel (fundo branco) recortada por
  flood fill a partir das bordas (só pixels claros/desaturados
  conectados à borda viram transparentes), erosão leve + feather
  para não deixar halo branco sobre o preto. Reflexos prateados
  internos preservados — conferido compondo sobre preto
  (`NothingX-hero-preview.png` em your_files).
- Asset `EarbudsHero.imageset` (PNG 900×860 transparente).
  Transporte `.b64` + `preGenCommand`/pre-build, mesmo mecanismo
  do ícone (o conector GitHub só aceita UTF-8).
- Conectado: fone grande em destaque no centro, brilho radial
  cinza sutil atrás (fone preto sobre fundo preto), bateria logo
  abaixo. Desconectado: imagem menor e esmaecida. Sem códigos
  técnicos.

## UI em inglês

Toda a UI visível em inglês: abas Home/ANC/EQ/Controls,
Connected/Disconnected/Searching, Battery Left/Right/Case,
Mode Normal/ANC/Transparency, Scene Indoor/Outdoor/Traffic/
Adaptive, Bands, Restore/Apply, presets Classic/Bass/Voice/
Treble, Disable touch control, Prompt volume, Diagnostics.
Valores de EQ com ponto decimal ("+2.5 dB"). O log TX/RX e os
comentários de código seguem em português (não são UI; traduzir
arriscaria testes sem ganho).

## Chips de modo alinhados

`NChip` expandido agora tem altura fixa (48), texto em 1 linha
(`lineLimit(1)` + `minimumScaleFactor`), mesma largura — corrige
a quebra "Transparên/cia" da v0.3.1. `NButton` idem (1 linha).

## Controls + remoção do dois aparelhos

- Controls redesenhada no padrão Nothing (ScreenHeader, seções
  com divisória, toggles brancos, slider + Apply reto):
  Disable touch control, Prompt volume, Adaptive ANC só estado,
  link Diagnostics escondido.
- **Dois aparelhos/multipoint removido por completo** a pedido do
  Gabriel (não funcionou para ele, não usa): UI, `setMultipoint`,
  estado de envio, leitura de estado ao conectar, frame em
  `ScalarControl`, entrada no `CommandRegistry`, referências em
  testes e validador. Restam só comentários históricos e um
  assert de ausência no teste de segurança.
- Diagnóstico escondido com textos em inglês, mesmo padrão
  visual (cards retos do design system).

## Fontes — decisão

O repositório `xeji01/nothingfont` traz NDot/NType82/Lettera,
mas **sem licença** e com crédito "NOTHING — All Rights
Reserved": são fontes proprietárias redistribuídas sem permissão
declarada. Decisão: **não embutir** fontes proprietárias.
Equivalentes abertos (Space Grotesk/Space Mono, OFL) exigiriam
baixar e embutir arquivos de fonte novos no build — ganho visual
marginal frente ao risco de quebrar o build nesta etapa final.
Mantida a tipografia do sistema + mono (SF Mono) do design
system das Etapas 1–2, que já entrega o caráter técnico Nothing.
Se um dia o app for publicado, essa decisão evita problema de
licença; trocar para Space Grotesk/Mono depois é mudança
isolada em `NothingDesign.swift`.

## Preservação

- Comandos restantes e confirmações intactos: ANC 0311, cenas
  0325 (Adaptive continua sem envio), EQ 0E02, toque 0313,
  volume 0320, baterias, diagnóstico somente-leitura.
  FF12/FF14/FF15 nunca escritos.
- Mudanças em Bluetooth/Features/Protocol limitadas à remoção
  do multipoint e a rótulos em inglês (sem tocar frames/fila).
- Validador Python 47/47. Varredura iOS 17+ limpa (alvo iOS 16;
  `RadialGradient`, `saturation`, `minimumScaleFactor` são APIs
  antigas). Compilação/testes Swift dependem do CI; validação
  visual/funcional é no iPhone do Gabriel.
