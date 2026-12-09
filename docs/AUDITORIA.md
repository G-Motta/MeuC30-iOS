# Auditoria — Meu C30 v0.1 → v0.2

Data: 2026-12-09. Backup integral da v0.1 feito antes de qualquer alteração
(pasta `backup/MeuC30-v0.1-original` + ZIP original, conferidos com diff).

## Inventário da v0.1 (8 arquivos, nenhum além da lista conhecida)

| Arquivo | Responsabilidade | Dependências | Correto | Bugs/riscos | Mudança na v0.2 |
|---|---|---|---|---|---|
| `MeuC30/MeuC30App.swift` | Entrada SwiftUI | SwiftUI, BLEManager | Simples e correto | — | `App/MeuC30App.swift` + `AppState` |
| `MeuC30/Protocol.swift` | Frame, parser, EQ | Foundation | Frame e EQ (freq. unsigned) | Parser inventava formato sem FF; sem limite de buffer; sem bytes brutos/data | `Protocol/PeatsProtocol.swift`: só formato observado, desconhecidos preservados, limite 512 |
| `MeuC30/BLEManager.swift` | Scan, conexão, fila, comandos, estado | CoreBluetooth | UUIDs do scan; não escrevia em FF12 | Pronto sem confirmar notify; fila por atraso fixo 90 ms; sem timeout; UI otimista; SETs sem evidência neste aparelho; bateria rotulada sem comprovação | Reescrito: ready só após notify confirmado, fila por callback+timeout, só leituras GET a pedido, valores brutos |
| `MeuC30/ContentView.swift` | Interface única | SwiftUI, UIKit | PT-BR, sem login | Botões fingiam confirmação; EQ liberado com firmware nil; presets como se aplicassem | Abas Início/ANC/EQ/Controles/Diagnóstico; controles bloqueados com selo |
| `project.yml` | XcodeGen | XcodeGen | Permissão Bluetooth, bundle ID | Sem target de testes; versão 0.1 | v0.2.0 + target de testes |
| `.github/workflows/build-ipa.yml` | Build IPA sem assinatura | GitHub Actions, XcodeGen | Compila e empacota | Sem testes, sem logs guardados | Testes no simulador + logs como artefato |
| `tools/validate_protocol.py` | Valida bytes | Python | Conferia frame/EQ | Afirmava "bateria direita 90%" sem prova; não prova aceitação pelo fone | Reescrito com limitação explícita e testes de parser |
| `README.md` | Documentação | — | Instalação honesta | Afirmava compatibilidade genérica e recursos como funcionais | Reescrito separando confirmado/hipótese/bloqueado |

## Evidência disponível

- **Confirmado por captura neste aparelho:** nome BLE `SP1076A`; serviços
  1800, 1801, `00001100-…`, `FF12`; características 1101 (Read/Write),
  1102 (Read/Notify, CCCD), FF14 (Notify), FF15 (Read/WriteWithoutResponse);
  um pacote recebido `FF 04 00 02 00 0A 83 07 00 5A` (contém o valor 90;
  componente **não** identificado).
- **Hipótese:** significado de todos os comandos 03xx/83xx, valores de ANC,
  EQ (vendor 001D, 0E02, bandas/Q/ganhos), firmware S22/0.7.5 como
  compatibilidade assumida.
- **Não testado:** tudo no hardware do usuário com este app; compilação iOS
  (ambiente sem Xcode — acontece no workflow).

## Tabela de comandos

Ver `MeuC30/Protocol/CommandRegistry.swift` — é a fonte única, exibida no
app. Resumo: leituras 0309/0306/0307/0323/0310/0324/0364/030E/0314/0312/
0327/0319 são hipótese e só rodam no diagnóstico a pedido; **toda alteração**
(0311/0325/0365/030F/0315/0313/0328/0320/033A/033B/EQ 0E02) está bloqueada
e nem existe método de envio no código da v0.2. FF12/FF14/FF15: nunca
escrever, nunca assinar notify. Sem firmware update, sem reset de fábrica.

## Tabela de funcionalidades

| Recurso | Status | Evidência | Testado no hardware? | Firmware | Observações |
|---|---|---|---|---|---|
| Scan/conexão BLE | Hipótese | Scan no nRF Connect | Não (este app) | — | Candidatos rotulados pelo motivo |
| Descoberta serviços/notify | Hipótese | Capturas do scan | Não | — | Ready só após notify confirmado |
| Diagnóstico TX/RX + exportar | Implementado | — | Não | — | Log local, sem dados pessoais |
| Leituras GET | Hipótese | 1 pacote capturado | Não | — | Só a pedido; resposta/timeout registrados |
| Bateria por componente | Bloqueado | Valor 90 sem componente | Não | — | Mostra payload bruto por comando |
| ANC/transparência/cenas | Bloqueado | Nenhuma neste aparelho | Não | — | Botões desabilitados |
| EQ aplicar | Bloqueado | Nenhuma neste aparelho | Não | — | Sliders/presets só locais |
| Jogo/multipoint/toque/filme | Bloqueado | Nenhuma | Não | — | Interruptores desabilitados |
| Volume de avisos | Bloqueado | Nenhuma | Não | — | Slider desabilitado |
| Encontrar fones | Bloqueado | Nenhuma | Não | — | Botões desabilitados |
| Firmware update/reset | Não implementado | — | — | — | Proibido por regra do projeto |

## Compilação

Resultado real neste ambiente: **não compilado** (Linux, sem Xcode/Swift).
O workflow do GitHub Actions compila, roda testes unitários no simulador e
guarda logs. IPA sem assinatura **não** é instalável diretamente: precisa
ser assinado (AltStore/SideStore/Xcode com Personal Team).

## Pendências que dependem do usuário

1. Instalar a v0.2, conectar e executar as leituras de diagnóstico.
2. Exportar o TXT e comparar, no mesmo momento, com os valores do app
   oficial (bateria L/R/estojo, ANC, firmware) — ver `docs/TESTE-NO-C30.md`.
3. Só depois liberar, um a um, os comandos confirmados.


## Atualização v0.2.1 (2026-12-09)

Correções de imports Combine, validação completa do cabeçalho `FF 04 00`,
timeout de resposta somente após escrita confirmada e proteção contra
callbacks atrasados/de outra característica. Detalhes, testes e limites em
`docs/CORRECOES_V0.2.1.md`. Continua sem compilação neste ambiente (sem
Xcode) e sem teste no hardware.
