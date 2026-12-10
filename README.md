# Meu C30 v0.2.7 — diagnóstico + modo ANC + EQ + bateria para o SOUNDPEATS C30 (iOS)

App nativo em português (SwiftUI + CoreBluetooth), para uso pessoal, sem
login, cadastro, anúncios, analytics ou internet.

A v0.2.7 conecta, descobre serviços, confirma o notify, lê
**firmware e as três baterias automaticamente** (polling de 90s em
primeiro plano, frescor honesto: confirmado/desatualizado/
indisponível) e executa **leituras de diagnóstico** a pedido do
usuário, registrando TX/RX com horário em milissegundos. Alterações
liberadas: os botões de modo **Normal/ANC/Transparência** (SET 0311,
validado neste aparelho, confirmado só pela releitura) e **Aplicar
EQ ao fone** (9 frames 0E02 no vendor 001D, validado neste aparelho;
sem leitura de confirmação, o app diz apenas "enviado"). Modo jogo
foi removido da interface a
pedido do usuário (só a leitura segue no diagnóstico). Todos os
outros comandos de alteração (cenas, multipoint, toque, filme,
volume de avisos, encontrar fone) continuam bloqueados. É melhor um
botão claramente desabilitado do que um que finge funcionar.

## Confirmado / hipótese / bloqueado

- **Confirmado por captura:** nome BLE `SP1076A`; serviços 1800, 1801,
  `00001100-D102-11E1-9B23-00025B00A5A5`, `FF12`; 1101 (Read/Write),
  1102 (Read/Notify), FF14 (Notify), FF15 (Read/WriteWithoutResponse).
- **Confirmado no aparelho (2026-12-09):** diagnóstico somente-leitura
  com 4 rodadas idênticas, comparado a prints do app oficial — firmware
  `S22_20251209_v0.7.5` (8309), estojo 30% via 8323, modo Normal via
  8310=0, desativar toque ligado via 8312=1, volume de avisos 45 via
  8319, cenas ANC 8324 como códigos brutos (11 ativo).
- **Hipótese:** ordem esquerdo (8306) / direito (8307) conforme
  documentação aberta — ainda não distinguida neste aparelho, pois ambos
  estavam em 100%; nomes das cenas ANC; demais significados.
- **Confirmado no aparelho (2026-12-10):** GET 0310 = 0 Normal,
  1 ANC, 2 Transparência; cena ativa 11 no Normal e 14 em
  ANC/Transparência; SET 0311=01 e =02 confirmados pela releitura e
  pelo som de troca de modo do fone.
- **EQ validado neste aparelho (v0.2.6, 2026-12-10):** comando 0E02
  no vendor 001D para o S22, 1 frame por banda, master -4,5 dB,
  ajuste do usuário somado ao ganho-base Classic — curva em zero
  reproduz byte a byte os frames Classic da gravação do app oficial
  num S22 de mesmo firmware. Sem leitura de confirmação conhecida;
  o usuário ouviu o EQ funcionar.
- **Bateria (v0.2.7):** módulo próprio com aceitação estrita
  (vendor 000A, característica 1102, payload [00, 0–100]) e estados
  confirmado/desatualizado/indisponível. Estojo confirmado; ordem
  esquerdo/direito continua hipótese até os níveis diferirem.
- **Bloqueado:** toda outra alteração de estado; escrita/notify em
  FF12/FF14/FF15; atualização de firmware; reset de fábrica.

Detalhes em `docs/AUDITORIA.md` e no registro de comandos
`MeuC30/Protocol/CommandRegistry.swift`.

## Estrutura

```
MeuC30/App/         entrada e estado local
MeuC30/Bluetooth/   constantes, fila de escrita, BLEManager
MeuC30/Protocol/    frame/parser, registro de comandos, logger
MeuC30/Features/    estados de validação e modelo de EQ local
MeuC30/Views/       Início, ANC, EQ, Controles, Diagnóstico
Tests/              testes unitários (parser, fila, EQ, bloqueios)
tools/              validador Python (não prova aceitação pelo fone)
docs/               auditoria e roteiro de teste no aparelho
```

## Compilar e instalar (sem Mac)

1. Suba esta pasta num repositório **privado** do GitHub.
2. Em **Actions**, rode o workflow: ele gera o projeto com XcodeGen, roda os
   testes unitários no simulador, compila para iPhone e guarda logs + IPA.
3. O IPA gerado é **sem assinatura** e não instala direto: assine com seu
   Apple ID gratuito via AltStore (Windows) ou SideStore (iPhone). Assinatura
   gratuita vale 7 dias, até 3 apps. Com Mac/Xcode, use seu Personal Team.
4. Não coloque certificados nem segredos no repositório.

## Uso

1. Feche o app oficial (só um app segura o canal por vez).
2. **Procurar meu fone** → conecte no candidato `SP1076A`.
3. Confira "notify confirmado" e a lista de serviços em Diagnóstico.
4. Toque em **Executar leituras de diagnóstico** e compare com o app
   oficial seguindo `docs/TESTE-NO-C30.md`.
5. Exporte o TXT do log e envie para análise antes de liberar qualquer
   controle.

## Validação local

`python3 tools/validate_protocol.py` confere frame/parser contra o pacote
capturado. Isso não prova que o C30 aceita os comandos. Teste unitário,
teste de captura e teste real no hardware são coisas diferentes.

Correções da v0.2.2: `docs/CORRECOES_V0.2.1.md`. Parser/fila: `docs/PROTOCOLO_E_FILA.md`.

Correções da v0.2.2: `docs/CORRECOES_V0.2.2.md`.

Correções da v0.2.4: `docs/CORRECOES_V0.2.4.md`.

Correções da v0.2.5: `docs/CORRECOES_V0.2.5.md`.
