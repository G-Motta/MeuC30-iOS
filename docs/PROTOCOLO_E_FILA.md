# Parser e fila BLE

## Parser (`PacketParser`)
Formato único aceito: `FF 04 00 [comprimento] [vendor:2] [comando:2] [payload]`.
- Valida os três bytes fixos assim que chegam, mesmo fragmentado.
- Payload menor que o declarado: espera no buffer.
- Bytes além do declarado: próximo pacote ou desconhecido no log.
- Cabeçalho malformado: preservado como desconhecido, ressincroniza no
  próximo FF. Nenhum formato alternativo é inventado.
- Buffer máximo de 512 bytes; acima disso, descarte registrado no log.

## Fila (`DiagnosticQueue`)
Fases: na fila → escrevendo → aguardando resposta → concluído.
1. Item entra na fila (log FILA).
2. É enviado em 1101 com resposta (log TX).
3. Callback confirma a escrita (log próprio; NÃO é execução pelo fone).
4. Só então começa o timeout de resposta.
5. Resposta 83xx correspondente conclui; fora de ordem é registrada e
   ignorada; timeout conclui com erro registrado.
Callback atrasado (timeout/cancelamento/desconexão) ou de outra
característica nunca conclui um item novo. FF12/FF14/FF15 ficam fora do
fluxo: sem escrita e sem notify.

Reconectar chama `beginNewSession()`: a expectativa de callback atrasado da
conexão anterior é zerada. A associação de resposta confere comando, vendor
(`000A`) e característica de origem (1102).
