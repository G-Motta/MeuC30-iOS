# v0.2.4 — exibição somente leitura de estados confirmados

Base: v0.2.3 preservada intacta em `backup/MeuC30-v0.2.3-original`
(diff de conteúdo idêntico verificado antes das alterações).

## Evidência

Diagnóstico executado no C30 do usuário em 2026-12-09: conexão e notify
confirmados, 4 rodadas, 12 consultas GET por rodada, todas respondidas
com payloads idênticos. Prints do app oficial minutos depois: esquerdo
100%, direito 100%, estojo 30%, modo Normal, "Disable touch control"
ligado, preset de EQ Bass boost, firmware v0.7.5 (mais recente).

## Confirmado (exibido na UI)

- Firmware 8309: `S22_20251209_v0.7.5`.
- Estojo 8323: `00 1E` = 30%.
- Modo 8310: `00 00` = Normal.
- Desativar toque 8312: `00 01` = ligado.
- Volume de avisos 8319: `00 2D` = 45 (valor não aparecia no print).

## Hipótese marcada na UI/docs

- Esquerdo 8306 / direito 8307 conforme documentação aberta do
  protocolo; ordem ainda não distinguida neste aparelho (ambos 100%).
  Distinguir exige captura com percentuais diferentes.
- Cenas ANC 8324 (`12 00 13 00 14 00 11 01`) exibidas como códigos
  brutos com o ativo destacado; nomes não inventados.

## Correção e interface local do EQ

- Encaixe/snap de 0,5 dB na faixa -6...+6, valor numérico por banda,
  marcas a cada 1 dB, zero destacado, banda ativa com valor grande ao
  arrastar e háptico leve por passo. Presets/sliders apenas locais.

- Rótulo da última banda do EQ: `16K` (o formato anterior gerava
  "2e+01 k"), conforme print do app oficial.

## Continua bloqueado

Nenhum controle de alteração foi liberado e não há código de envio SET
nesta versão: ANC/EQ/jogo/multipoint/toque/filme/volume/localizar
seguem desabilitados. FF12/FF14/FF15 nunca são escritos. Compilar e
passar nos testes não prova funcionamento no fone; a v0.2.4 precisa ser
instalada e comparada no aparelho.
