# Correções v0.2.1

| Problema | Arquivo | Correção | Teste criado | Resultado |
|---|---|---|---|---|
| `ObservableObject`/`@Published` só com Foundation | `App/AppState.swift`, `Protocol/ProtocolLogger.swift` | `import Combine` nos dois; busca em todo o projeto confirmou os demais (BLEManager já tinha) | Busca textual por ObservableObject/@Published/subjects/AnyCancellable | OK na busca; compilação Swift não executada (sem Xcode) |
| Parser aceitava cabeçalho com 2º/3º byte errado | `Protocol/PeatsProtocol.swift` | Valida `FF 04 00` assim que os bytes chegam, comprimento declarado e limite; malformado vira desconhecido preservado e ressincroniza | Swift: segundo/terceiro byte, fragmentado, concatenado, payload menor/maior, incompleto, limite, desconhecido, ressincronização. Python espelhado | Python 22/22 PASS; Swift criado, não executado aqui |
| Timeout de resposta começava ao enfileirar/enviar | `Bluetooth/BLEManager.swift`, `Bluetooth/BLECommandQueue.swift` | Fila em fases; prazo de resposta só após callback de escrita confirmado | Swift/Python: timeout só após escrita, fluxo normal | Python PASS; Swift não executado aqui |
| Callback podia concluir item errado | idem | Id interno por item, fase obrigatória, característica conferida, contador de callbacks atrasados ignorados, resposta fora de ordem ignorada | Swift/Python: atrasado, outra característica, desconexão, cancelamento, erro, próximo só após conclusão | Python PASS; Swift não executado aqui |
| Log/UI misturavam escrita confirmada com execução | `Views/DiagnosticsView.swift`, `Views/HomeView.swift`, BLEManager | Fases FILA/TX/escrita confirmada/aguardando/RX/TIMEOUT/ERRO e `diagnosticPhase` na tela | Revisão de código | Sem teste de UI/hardware |

## O que ainda não foi validado no hardware
- Compilação Swift/Xcode e testes unitários no simulador (rodam no workflow).
- Conexão, notify, respostas e timeouts no C30 real.
- Significado de qualquer payload, incluindo o valor 90 (0x5A).
- Todos os comandos de alteração: continuam bloqueados.
