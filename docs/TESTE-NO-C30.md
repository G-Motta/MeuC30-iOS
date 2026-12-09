# Roteiro de teste no C30 (para validar e liberar recursos)

Objetivo: transformar hipóteses em evidência, sem enviar comando de
alteração nenhum nesta etapa.

## Antes

1. Carregue os fones e o estojo até valores diferentes entre si, se possível
   (ex.: use um fone só por um tempo). Valores diferentes ajudam a identificar
   qual comando é esquerdo/direito/estojo.
2. No app oficial, anote/print: bateria esquerda, direita e estojo; modo ANC
   atual; firmware exibido. Anote o horário.
3. Feche o app oficial completamente.

## No Meu C30 v0.2.1

1. Procurar meu fone → conectar no `SP1076A`.
2. Confirmar em Diagnóstico: serviços listados e "notify em 1102 habilitado
   e confirmado".
3. Executar leituras de diagnóstico. Esperar terminar (resposta ou timeout
   por comando).
4. Exportar o TXT do log (Diagnóstico → Exportar TXT → Compartilhar).
5. Enviar o TXT junto com os valores anotados do app oficial e o horário.

## Como a liberação vai acontecer depois

- Bateria: casar 0306/0307/0323 com os valores oficiais do mesmo momento;
  repetir com valores diferentes para confirmar.
- ANC/ajustes: só depois de captura de alteração no app oficial (TX/RX),
  um recurso por vez, conferindo resposta e persistência após reconectar.
- EQ: capturar alteração no app oficial mudando uma banda por vez; comparar
  payloads; confirmar limites, master e Q; só então habilitar Aplicar.
- Encontrar fone: validar comando/resposta com o fone fora do ouvido.

Enquanto isso não acontece, os botões continuam bloqueados de propósito.

6. Conferir no log as fases separadas: FILA → TX enviado → escrita
   confirmada pelo CoreBluetooth → RX resposta ou TIMEOUT. Escrita
   confirmada não é comando executado.
