# v0.2.8 — controles liberados, remoções e diagnóstico escondido

Autorização explícita do usuário (2026-12-10): remover encontrar
fones e modo filme, liberar o restante dos controles e deixar os
diagnósticos numa área escondida. Design final fica para depois;
esta versão faz só a limpeza visual mínima.

## Liberado (SET documentado + confirmação por releitura)

Mesmo padrão seguro do modo ANC: conexão pronta (notify 1102
confirmado), firmware S22 lido na sessão, um envio por toque, sem
reenvio automático, estados honestos, log completo. A escrita
confirmada pelo Bluetooth nunca é tratada como execução.

- **Desativar toque**: SET `0313` 0/1, releitura GET `0312`
  (1 = desativado, confirmado contra o app oficial).
- **Dois aparelhos**: SET `0315` 0/1, releitura GET `0314`. A UI
  avisa que pode desconectar/reconfigurar e pede confirmação
  explícita antes de enviar.
- **Volume dos avisos**: SET `0320` na faixa documentada 0–100,
  releitura GET `0319` (leitura 45 capturada neste aparelho).
- **Cenas ANC**: SET `0325` com o código da cena em 1 byte,
  releitura GET `0324` (cena ativa). Códigos exibidos sem nomes
  inventados; toque num código para aplicá-lo.

Ao conectar, além de firmware e baterias, o app lê o estado atual
dos controles (GETs `0310/0324/0312/0314/0319/0364`, somente
leitura) para a UI não fingir estado.

## Removido

- **Encontrar fones** e **modo filme**: fora da UI e do registro
  de comandos (sem SET, sem leitura no diagnóstico).
- **Modo jogo**: continua fora (só a leitura `030E` no diagnóstico).
- Aba **Diagnóstico** saiu da barra principal; o acesso fica em
  Controles → "Diagnóstico (avançado)", com leituras manuais,
  serviços e log/exportar funcionais.

## Não liberado, e por quê

- **ANC adaptativo** (`0364`): somente leitura. O comando de
  alteração não está confirmado para este aparelho e não foi
  inferido.
- **Gestos/custom keys**: sem formato completo sustentado para
  liberar nesta versão; nenhum código de envio.
- FF12/FF14/FF15 continuam sem escrita/notify.

## Testes

- Validador Python espelhado: 47/47 (frames dos controles e
  confirmação só pelo valor alvo na releitura).
- Swift: novos `ControlsTests` (6) — total esperado no CI: 61.
  Compilar/testar não prova funcionamento no fone; cada controle
  precisa do teste no hardware, um por vez.
