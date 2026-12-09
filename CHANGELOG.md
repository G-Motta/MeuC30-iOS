# Histórico de alterações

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
