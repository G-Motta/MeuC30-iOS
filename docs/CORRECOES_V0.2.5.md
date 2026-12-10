# v0.2.5 (build 7) — modo ANC liberado para teste

## Evidência que liberou
Diferencial via app oficial no C30 do usuário (firmware
S22_20251209_v0.7.5, 2026-12-10), relendo com o Meu C30 após cada
mudança: GET 0310 = `00 00` Normal, `00 01` ANC, `00 02`
Transparência. Cena ativa 8324: Normal → código 11; ANC/Transparência
→ código 14. Todo o resto permaneceu igual.

## O que mudou
- **Somente** os botões Normal/ANC/Transparência foram desbloqueados.
  Cenas, adaptativo, jogo, dois aparelhos, toque, filme, volume de
  avisos, aplicar EQ e encontrar fones continuam bloqueados na UI e
  sem código de envio. FF12/FF14/FF15 nunca são escritos.
- SET documentado na pesquisa aberta do protocolo registrada no
  projeto: comando `0311`, payload de 1 byte com o valor. Frame no
  formato já observado nas leituras
  (`FF 04 00 [comprimento] [vendor 000A] [comando] [payload]`):
  - Normal: `FF 04 00 01 00 0A 03 11 00`
  - ANC: `FF 04 00 01 00 0A 03 11 01`
  - Transparência: `FF 04 00 01 00 0A 03 11 02`
- Implementação própria a partir dos fatos do protocolo; nenhum
  código de terceiros copiado.

## Segurança do envio
- Só com conexão pronta (notify 1102 confirmado) **e** firmware S22
  lido nesta sessão (resposta 8309 após conectar). Sem isso, botões
  desabilitados com o motivo na tela.
- Um SET por toque; botões desabilitados durante envio/confirmação;
  nunca há reenvio automático.
- O SET pode não ter ACK: após a escrita, o app relê GET 0310 e 0324.
  Releitura com o valor alvo = **confirmado**; outro valor, timeout ou
  erro = **falhou**, sem reenviar. Estados na UI: enviando / aguardando
  confirmação / confirmado / falhou. Log TX/RX completo.
- Desconexão durante o envio marca falha honesta.

## Testes
- Novos testes Swift (`ANCModeTests`): codificação do frame SET para
  0/1/2, interpretação da releitura, estados de envio e item de fila
  sem ACK liberando a releitura. Rótulos 1=ANC e 2=Transparência
  (confirmado) no mapeamento somente-leitura.
- Validador Python espelhado: 33/33.

## Honestidade
Compilar e passar nos testes **não** prova que o SET funciona no
fone. O comando 0311 ainda não foi enviado a este aparelho; a prova é
o teste do usuário: tocar num modo e ver "confirmado pela releitura"
(ou o log mostrando a falha, sem reenvio).
