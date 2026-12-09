# Correções v0.2.2

Origem: auditoria da v0.2.1 (integridade, Python 22/22 e backup aprovados;
compilação e teste no C30 pendentes).

## 1. Callback atrasado entre reconexões
Problema: `expectedStaleCallbacks` podia sobreviver a uma desconexão; se o
callback antigo nunca chegasse, a confirmação legítima do primeiro comando
após reconectar seria ignorada como atrasada.
Correção (`BLECommandQueue.swift` + `BLEManager.swift`):
- `beginNewSession()` ao conectar: limpa fila, fase e a contagem de
  callbacks atrasados esperados.
- `cancelAll(disconnected: true)` no caminho de desconexão não incrementa a
  contagem. Cancelamento mantendo a conexão continua contando, e callback
  atrasado dentro da mesma conexão continua ignorado.
Testes: reconexão sem callback antigo aceita confirmação legítima;
cancelamento por desconexão não espera callback atrasado. Python PASS;
Swift criado, não executado aqui (sem Xcode).

## 2. Associação de respostas
`handleReply` agora confere comando esperado, vendor (`000A`) e
característica de origem (1102) antes de concluir a consulta pendente.
Resposta que não confere é registrada no log sem concluir nada.
Testes: vendor errado ignorado; característica errada ignorada.

## Limites honestos
- Testes Python são espelho da lógica; não substituem os 28 testes Swift,
  que precisam rodar no GitHub Actions.
- Compilação iOS e teste no SOUNDPEATS C30 continuam pendentes.
- Nenhum comando de alteração foi liberado; FF12/FF14/FF15 sem escrita/notify.
