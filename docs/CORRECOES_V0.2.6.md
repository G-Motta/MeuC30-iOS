# v0.2.6 — Aplicar EQ ao fone (build 8)

## Evidência que liberou
- Escolha explícita do usuário: próximo controle = aplicar EQ.
  Modo jogo NÃO entra no app (pedido dele): controle removido da
  UI, sem SET no registro; só a leitura 030E segue no diagnóstico.
- Pesquisa aberta registrada no projeto + gravação do app oficial
  num C30 S22_20251209_v0.7.5 (mesmo firmware): EQ do S22 é
  comando `0E 02` no vendor `00 1D` (não `0E 01`), 9 bandas,
  master gain -4,5 dB, ajuste do usuário somado ao ganho-base da
  curva Classic. Payload por banda (10 bytes, big-endian):
  `[9, índice 1-9, master×60 s16, Hz×3 u16, (base+ajuste)×60 s16,
  Q×4096 truncado u16]`. Frame: `FF 04 00 0A 00 1D 0E 02 <payload>`.
- Correção de premissa: uma nota anterior dizia "S22 = EQ v1,
  comando 0E 01"; a gravação e a tabela por modelo mostram 0E02
  para o S22. Vale a gravação.
- Curva em zero reproduz byte a byte os 9 frames Classic da
  gravação (teste Swift + validador Python com esses vetores).

## O que mudou
- Novo `Features/EQApply.swift`: codificação dos 9 frames e estado
  honesto do envio (enviando banda N / enviado sem confirmação /
  falhou na banda X).
- `BLEManager.applyEQ`: só com conexão pronta + notify 1102 +
  firmware S22 lido nesta sessão; toque explícito; 9 frames pela
  fila existente, sem reenvio automático; falha numa banda cancela
  o restante e reporta a banda. Diagnóstico/ANC/EQ se excluem.
- EQ é somente escrita: sem leitura de confirmação conhecida, a UI
  diz "enviado — sem confirmação de leitura; confira pelo som/app
  oficial", nunca "confirmado". Respostas espontâneas são só
  registradas no log.
- UI: botão "Aplicar ao fone" habilitado nas condições acima;
  curva enviada vs alterações pendentes indicados; snap 0,5 dB,
  marcas e valor numérico mantidos; presets locais mantidos.
- Registro: EQ vira `.untested`, modo ANC vira `.confirmed`
  (validado na v0.2.5), jogo sem SET. Demais controles bloqueados
  e sem código de envio; FF12/FF14/FF15 nunca escritos.

## Testes
- Swift novos `EQApplyTests` (4): vetores Classic da gravação,
  ajuste somado à base com ganhos negativos e 16K, rótulos de
  estado sem alegar confirmação, fila dos 9 frames sem ACK.
- Validador Python espelhado com os mesmos vetores.
- Compilar e passar nos testes **não** prova que o fone aceita os
  frames: a prova é o teste do usuário ouvindo a diferença.
