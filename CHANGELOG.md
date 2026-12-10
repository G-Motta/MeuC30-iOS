# Histórico de alterações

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
