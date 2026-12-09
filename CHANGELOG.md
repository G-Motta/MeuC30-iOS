# Histórico de alterações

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
