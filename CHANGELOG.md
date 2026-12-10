# Histórico de alterações

## v0.6.3 — 2026-12-10 (SoundPEATS+, build 20)
- **Widget de bateria removido** (extensão, App Group e
  entitlements): no Sideloadly o App Group não é
  provisionado, então o widget nunca recebia dados
  (UNAVAILABLE) e ainda consumia um slot/App ID extra do
  Apple ID gratuito. Gabriel escolheu remover para
  recuperar o slot. Reinstalar por cima remove a extensão.
- Barra cápsula de bateria preservada (`BatteryBarFill`
  movida de `Shared/` para o app); pull-to-refresh,
  Transparency em 1 linha, reconexão automática, gráfico
  do EQ, notificação de bateria baixa e haptics intactos.
- Sem alteração de BLE/protocolo/comandos. Detalhes em
  docs/V0.6.3.md.

## v0.6.2 — 2026-12-10 (SoundPEATS+, build 19)
- Pull-to-refresh na página principal: puxar para baixo relê
  bateria + estado dos controles se conectado (mesmos GETs
  validados, spinner até a fila esvaziar) ou
  procura/reconecta ao periférico conhecido se desconectado.
  Sem comando novo, sem SET repetido. Detalhes em
  docs/V0.6.2.md.

## v0.6.1 — 2026-12-10 (SoundPEATS+, build 18)
- Chip de modo "Transparency" em uma linha só (fonte encolhe,
  sem quebrar a palavra); presets/cenas seguem com 2 linhas.
- Barra de bateria contínua arredondada estilo Apple (cápsula
  proporcional) no app e no widget, substituindo os segmentos;
  cores por faixa e percentual mantidos, sem dado = vazia.
- Widget adota `containerBackground` (iOS 17+, fallback iOS 16),
  removendo o aviso "Please adopt containerBackground API".
- Sem alteração de BLE/protocolo/comandos. Detalhes em
  docs/V0.6.1.md.

## v0.6.0 — 2026-12-10 (SoundPEATS+, build 17)
- Widget de bateria (WidgetKit): extensão
  `com.gabriel.meuc30.widget` + App Group; retrato honesto
  com horário/desatualizado, cores por faixa. **No sideload
  com Apple ID gratuito a extensão consome um App ID/slot
  extra (limite de 3 apps)** — ver docs/V0.6.0.md.
- Reconexão automática ao abrir/voltar ao primeiro plano
  (periférico conhecido), respeitando desconexão manual.
- Gráfico da curva do EQ acima dos sliders (só visualização).
- Notificação local de bateria baixa (<20%, rearme >25%) e
  haptic de sucesso nas confirmações por releitura.
- Design: superfícies cinza escuras arredondadas, SF Symbols,
  títulos do sistema/mono nos números, microanimações.
  Identidade preto/branco/vermelho preservada; BLE/comandos
  intactos. Detalhes em docs/V0.6.0.md.

## v0.5.1 — 2026-12-10 (SoundPEATS+, build 16)
- Ajustes de UI enviados pelo Gabriel, aplicados como enviados:
  fundo preto fixo sob a barra de status (`safeAreaInset`);
  rótulos do EQ com unidade (Hz/kHz, `displayLabel`); slider
  customizado `CenteredSlider` preenchendo a partir do centro
  (zero); `NChip` com até 2 linhas.
- Sem alteração de BLE/protocolo/comandos. Detalhes em
  docs/V0.5.1.md.

## v0.5.0 — 2026-12-10 (SoundPEATS+, build 15)
- Nome exibido **SoundPEATS+** e ícone novo (variante preta da
  imagem do Gabriel, recorte fiel 1024); Bundle ID preservado.
- Home: hero, bateria e modelo C30 só após conexão BLE real
  confirmada, com transição suave; somem ao desconectar, sem
  valores antigos como atuais.
- Bateria: cores por faixa oficial (verde 70–100, amarelo 20–69,
  vermelho <20), porcentagem sempre visível.
- Bateria automática: ciclo 60s, retry de 15s com fila ocupada e
  leitura ao voltar ao primeiro plano (antes: 90s pulando ciclo);
  botão manual removido. Só GETs validados.
- Página única rolável estilo oficial (modos, Equalizer
  expansível, controles); SCENE só com ANC selecionado.
  Detalhes em docs/V0.5.0.md.

## v0.4.0 — 2026-12-10 (versão final, build 14)
- Hero flutuando: removido o brilho radial retangular da Home;
  PNG transparente (verificado) direto sobre o fundo preto.
- Adaptive liberado: diferencial confirmado neste aparelho
  (oficial: cena 11 + 8364=00 01). Toque numa cena envia
  SET 0365 (1 Adaptive / 0 demais) + SET 0325 + releituras
  0364/0324, sem repetição; confirmação honesta pelas releituras.
  Toggle Adaptive ANC em Controls funcional pelo mesmo caminho.
- 12 presets oficiais de EQ do S22 (curva completa
  frequência/Q/ganho) substituem os aproximados; ajuste manual
  somado ao ganho do preset; Apply 0E02 sem readback honesto.
- Gestos somente leitura (GET 03AA) exibidos em Controls em
  inglês, sem códigos crus; escrita 03AB não implementada.
- Diagnóstico: manufacturer data do advertisement no log de
  scan, redigido (endereço omitido; formato desconhecido só
  comprimento + hash). Nada novo na UI normal.
- Parser: aceita FF03; listas com cabeçalho 00 (payload ímpar);
  bateria status 01/02 ignorado e FF = desconhecido.
- Detalhes e decisões em docs/V0.4.0_FINAL.md. Versão 0.4.0,
  build 14.

## v0.3.2 — 2026-12-10 (Etapa 3 Nothing UI, final)
- Hero na tela inicial: foto dos fones do Gabriel com fundo
  recortado (PNG transparente, flood fill das bordas + feather,
  sem halo branco), grande em destaque quando conectado com
  brilho radial cinza sutil, menor/esmaecida desconectado;
  bateria abaixo. Asset via .b64 + preGenCommand (como o ícone).
- UI toda em inglês (Home/ANC/EQ/Controls, Connected, Battery
  Left/Right/Case, Transparency, Indoor/Outdoor/Traffic/
  Adaptive, Apply/Restore, Diagnostics); EQ com ponto decimal.
  Log TX/RX segue em português.
- Chips de modo com mesma altura/largura e texto em 1 linha
  (lineLimit + minimumScaleFactor): corrige a quebra
  "Transparência" da v0.3.1.
- Controls redesenhada no padrão Nothing; diagnóstico escondido
  em inglês. Dois aparelhos/multipoint removido por completo
  (UI, envio, registro, testes, validador) a pedido do Gabriel.
- Fontes: NDot/NType proprietárias NÃO embutidas (repo sem
  licença, All Rights Reserved); mantidos sistema + mono.
  Decisão documentada em docs/ETAPA3_NOTHING_UI.md.
- Comandos restantes/confirmações intactos; Adaptativo segue
  sem envio. Versão 0.3.2, build 13.

## v0.3.1 — 2026-12-10 (Etapa 2 Nothing UI)
- Nome exibido do app: **Nothing X** (cabeçalho da tela principal
  e CFBundleDisplayName; bundle id mantido para instalar por cima).
- Ícone escolhido pelo Gabriel (fundo branco, X preto/cinza,
  ponto vermelho), ampliado de 512 para 1024 sem redesenho.
- Limpeza de códigos/textos técnicos em todas as telas normais:
  sem nome BLE, firmware só como v0.7.5, sem subtítulo de
  scan/sinal, sem códigos de cena nem textos de releitura;
  códigos só no diagnóstico escondido. Microcopy curta de estado.
- ANC reformulado: modos como chips retos (corrigido o
  branco-sobre-branco do selecionado) e cenas com nome
  Interno/Externo/Trânsito/Adaptativo (mapeamento a confirmar
  por diferencial; Adaptativo só como estado, sem envio).
- EQ reformulado: presets em chips, snap de 0,5 dB/marcas/valor
  numérico preservados, ações em botões retos, estado curto.
- Controles: só limpeza de textos (redesign é a Etapa 3).
- Nenhuma mudança em Bluetooth/Features/Protocol. Versão 0.3.1,
  build 12.

## v0.3.0 — 2026-12-10 (Etapa 1 Nothing UI)
- Fundação visual: novo `MeuC30/DesignSystem/` com tokens
  (preto/branco/cinzas, vermelho só acento pontual, espaçamentos
  4–64, divisórias hairline, cantos retos, mono do sistema) e
  componentes reutilizáveis (NSectionLabel, NSpecRow, NButton,
  NChip, NListTile, NDivider, NBatteryBar segmentada).
- Tema só escuro, fundo preto, sem azul padrão; ícone próprio
  do app (asset catalog, PNG 1024 single-size universal/ios;
  decodificado via preGenCommand — correção do IPA sem ícone).
- Tela Início reformulada: cabeçalho técnico, estado da conexão,
  firmware como spec row, bateria L/R/estojo com barras
  segmentadas e estados honestos curtos. Removidos o aviso de
  ordem E/D (ordem confirmada no hardware) e o card Recursos.
- ANC/EQ/Controles/diagnóstico: só legibilidade no tema escuro;
  redesign é Etapa 2/3. Multipoint permanece (remoção na Etapa 3).
- Nenhuma mudança em Bluetooth/Features/Protocol, comandos ou
  estados. Versão 0.3.0, build 11.

## v0.2.8 — 2026-12-10
- Liberados, por autorização do usuário e com SET documentado +
  confirmação por releitura: desativar toque (0313/0312), dois
  aparelhos (0315/0314, com aviso e confirmação explícita), volume
  dos avisos (0320/0319, faixa 0–100) e cenas ANC (0325/0324,
  códigos sem nomes inventados). Um envio por toque, sem reenvio.
- Removidos a pedido do usuário: encontrar fones e modo filme
  (UI e registro); modo jogo continua fora.
- Diagnóstico escondido: saiu da barra principal, acesso em
  Controles → "Diagnóstico (avançado)".
- ANC adaptativo somente leitura (SET não confirmado, não
  inferido); gestos não liberados.
- Versão 0.2.8, build 10. Controles novos ainda não testados no
  hardware: compilar não prova funcionamento no fone.

## v0.2.7 — 2026-12-10
- Módulo de bateria (`Features/BatteryMonitor.swift`), puro e
  testável, separado de ANC/EQ: componentes esquerdo/direito/estojo
  com percentual, horário, fonte (diagnóstico/automática/
  espontânea/manual), disponibilidade (desconhecido/indisponível/
  desatualizado/confirmado) e confiança (estojo confirmado, ordem
  E/D hipótese).
- Aceitação estrita: vendor 000A, característica 1102, comando
  8306/8307/8323, payload [status, percentual] com status 00 e
  valor 0–100, sessão atual. Inválido nunca apaga leitura boa;
  pacote de sessão antiga é descartado. Corrige o `handle()` que
  sobrescrevia o observado antes de validar.
- Frescor: desconectar marca tudo desatualizado na hora (valor
  esmaecido + horário); reconectar continua desatualizado até nova
  leitura; conectado sem leitura há >3 min = desatualizado;
  timeout/erro sem leitura válida na sessão = indisponível;
  nunca lido = desconhecido. Sem leitura confiável a UI mostra
  "Indisponível" (estojo inclusive, sem estimar pelo LED).
- Atualização: leitura automática de firmware + 3 baterias ao
  ficar ready, polling de 90s só em primeiro plano com fila
  ociosa (para em background/desconexão) e botão "Atualizar
  bateria". Só GETs já validados; nenhum comando novo.
- Versão 0.2.7, build 9. Compilar não prova funcionamento no fone.

## v0.2.6 — 2026-12-10
- Desbloqueia SOMENTE "Aplicar EQ ao fone" (escolha do usuário),
  além do modo ANC já validado. Modo jogo removido da interface a
  pedido do usuário; só a leitura 030E segue no diagnóstico.
- Frame EQ do S22: vendor 001D, comando 0E02 (não 0E01), 1 frame
  por banda, payload [9, índice, master -4,5 dB×60, Hz×3,
  (base Classic + ajuste)×60, Q×4096 truncado] em big-endian.
  Curva em zero reproduz byte a byte os frames Classic da gravação
  do app oficial num C30 S22 de mesmo firmware.
- Envio seguro: só com notify confirmado + firmware S22 lido na
  sessão, por toque explícito, 9 frames pela fila, sem reenvio
  automático; falha numa banda para o restante e reporta a banda.
  Sem leitura de EQ conhecida: estado final é "enviado — sem
  confirmação de leitura", nunca "confirmado".
- Versão 0.2.6, build 8. Envio de EQ ainda não testado no hardware:
  compilar não prova funcionamento no fone.

## v0.2.5 — 2026-12-10
- Desbloqueia SOMENTE os botões de modo Normal/ANC/Transparência,
  após diferencial via app oficial neste aparelho confirmar
  GET 0310 = 0/1/2 (2026-12-10). SET 0311 com payload de 1 byte,
  frame `FF 04 00 01 00 0A 03 11 <valor>`.
- Envio seguro: só com notify confirmado + firmware S22 lido na
  sessão; um SET por toque, sem reenvio automático; confirmação
  somente pela releitura do GET 0310 (e 0324). Estados honestos:
  enviando / aguardando confirmação / confirmado / falhou.
- Rótulos 1=ANC (confirmado) e 2=Transparência (confirmado).
- Todos os outros controles continuam bloqueados e sem código de
  envio; FF12/FF14/FF15 sem escrita.
- Versão 0.2.5, build 7. O SET ainda não foi testado no hardware:
  compilar não prova funcionamento no fone.

## v0.2.4 — 2026-12-09
- Somente leitura: exibe estados confirmados pela captura de diagnóstico
  no C30 comparada com prints do app oficial — firmware
  S22_20251209_v0.7.5, estojo via 8323, modo Normal via 8310=0,
  desativar toque via 8312, volume de avisos via 8319.
- Baterias 8306/8307 rotuladas esquerdo/direito conforme documentação
  aberta do protocolo, marcadas como ordem ainda não distinguida neste
  aparelho (ambas em 100% na captura).
- Cena ANC 8324 exibida como códigos brutos com a ativa destacada, sem
  nomes inventados.
- Rótulo da última banda do EQ corrigido para 16K (era "2e+01 k").
- Interface local do EQ: encaixe de 0,5 dB, valor numérico visível por
  banda, marcas a cada 1 dB com zero destacado, banda ativa destacada
  com valor grande ao arrastar e feedback háptico por passo. Continua
  sem aplicar ao fone.
- Versão 0.2.4, build 6. Nenhum controle de alteração liberado; nenhum
  código de envio SET; FF12/FF14/FF15 sem escrita.

## v0.2.3 — 2026-12-09
- Versão interna corrigida: CFBundleShortVersionString/CFBundleVersion mapeados
  de MARKETING_VERSION/CURRENT_PROJECT_VERSION (0.2.3, build 5).
- Strip de símbolos em Release (STRIP_INSTALLED_PRODUCT, COPY_PHASE_STRIP,
  DEPLOYMENT_POSTPROCESSING e strip explícito no empacotamento do IPA).
- Bluetooth desligado/indisponível invalida imediatamente o estado de
  conexão (sem ready obsoleto), cancela trabalho pendente e descarta
  callbacks de periférico antigo. Sem reconexão automática.
- Protocolo BLE inalterado; comandos SET continuam bloqueados.

## v0.2.2 — 2026-12-09
- Reconexão inicia nova sessão da fila: callback atrasado da conexão
  anterior que nunca chegou não ignora confirmação legítima.
- Cancelamento por desconexão não espera callback atrasado.
- Resposta só é associada conferindo comando, vendor e característica.
- 28 testes Swift criados; validador Python espelhado com 26 testes.

## v0.2.1 — 2026-12-09
- `import Combine` em AppState e ProtocolLogger.
- Parser valida o cabeçalho completo `FF 04 00`, comprimento e limite.
- Timeout de resposta só começa após a escrita ser confirmada.
- Fila BLE vira máquina de estados com proteção contra callback atrasado,
  de outra característica, fora de ordem, timeout e desconexão.
- Interface e log distinguem fila, envio, escrita confirmada, aguardando
  resposta, resposta recebida, timeout e erro.
- 24 testes Swift criados; validador Python espelhado com 22 testes.
- Recursos de alteração continuam bloqueados; FF12/FF14/FF15 sem escrita.

## v0.2 — 2026-12-09
- Versão de diagnóstico somente-leitura, com backup da v0.1.

## v0.1 — 2026-12-09
- Primeira versão; preservada intacta em backup.
