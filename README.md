# SoundPEATS+ (Meu C30) v0.6.3 — ANC + EQ + bateria + controles para o SOUNDPEATS C30 (iOS)

App nativo com UI em inglês (SwiftUI + CoreBluetooth), para uso pessoal, sem
login, cadastro, anúncios, analytics ou internet.

Conecta, lê **firmware, as três baterias e o estado dos controles
automaticamente** e controla o fone: modo **Normal/ANC/
Transparency** (SET 0311) e **EQ** (0E02), validados neste
aparelho, e — liberados na v0.2.8 com SET documentado e
confirmação por releitura — **desativar toque, volume dos
avisos e cenas ANC**. Encontrar fones, modo filme, modo jogo e
dois aparelhos foram removidos a pedido do usuário. O
diagnóstico (leituras manuais e log TX/RX) fica escondido em
Controls. Tela inicial com foto dos fones, bateria colorida por
faixa e modelo C30 somente após conexão confirmada. Página
única rolável estilo oficial, Equalizer expansível; SCENE só
no modo ANC.
Pull-to-refresh na página principal (puxar para baixo relê
bateria/estados ou reconecta). Sem widget/extensão desde a
v0.6.3 (removido para recuperar o slot do sideload; ver
`docs/V0.6.3.md`). Detalhes da v0.6.2 em
`docs/V0.6.2.md` (v0.6.1 em `docs/V0.6.1.md`, v0.6.0 em
`docs/V0.6.0.md`, v0.5.1 em
`docs/V0.5.1.md`, v0.5.0 em
`docs/V0.5.0.md`, v0.4.0 em `docs/V0.4.0_FINAL.md`).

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
- **Liberado para teste (v0.2.8):** toque, dois aparelhos, volume
  dos avisos e cenas ANC — SET documentado, confirmação só pela
  releitura; ainda não testados neste aparelho.
- **Adaptive (v0.4.0):** diferencial confirmado neste aparelho
  (oficial: cena 11 ativa + 8364=00 01); envio SET 0365 + cena
  0325 com confirmação por releitura, ainda a testar no aparelho.
- **Gestos (v0.4.0):** somente leitura (GET 03AA) em Controls.
- **Bloqueado:** escrita de gestos (03AB), escrita/notify em
  FF12/FF14/FF15, atualização de firmware e reset de fábrica.

Detalhes em `docs/AUDITORIA.md` e no registro de comandos
`MeuC30/Protocol/CommandRegistry.swift`.

## Estrutura

```
MeuC30/App/         entrada e estado local
MeuC30/Bluetooth/   constantes, fila de escrita, BLEManager
MeuC30/Protocol/    frame/parser, registro de comandos, logger
MeuC30/Features/    estados de validação e modelo de EQ local
MeuC30/Views/       Início, ANC, EQ, Controles, Diagnóstico
MeuC30/DesignSystem/ tokens e componentes Nothing UI (Etapa 1)
Tests/              testes unitários (parser, fila, EQ, bloqueios)
tools/              validador Python (não prova aceitação pelo fone)
docs/               auditoria e roteiro de teste no aparelho
```

## Compilar e instalar (sem Mac)

1. Suba esta pasta num repositório **privado** do GitHub.
2. Em **Actions**, rode o workflow: ele gera o projeto com XcodeGen, roda os
   testes unitários no simulador, compila para iPhone e guarda logs + IPA.
3. O IPA gerado é **sem assinatura** e não instala direto: assine com seu
   Apple ID gratuito (uso atual: Sideloadly no Windows). Assinatura
   gratuita vale 7 dias, até 3 apps — sem extensão, o SoundPEATS+
   ocupa 1 slot só. Com Mac/Xcode, use seu Personal Team.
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
