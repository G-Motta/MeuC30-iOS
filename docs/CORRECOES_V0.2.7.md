# v0.2.7 — Módulo de bateria (build 9)

## Evidência / auditoria
- Percentuais dos três componentes já comprovados no hardware via
  protocolo proprietário: 8306/8307 = 00 64, 8323 = 00 1E (estojo
  30%, igual ao app oficial). Ordem esquerdo/direito = hipótese da
  documentação aberta (ambos em 100% na captura).
- Sem Battery Service padrão (180F) no aparelho; iOS não expõe a
  porcentagem de acessórios. O pacote antigo `...83 07 00 5A`
  continua sem significado confirmado e não é interpretado.
- Auditoria da v0.2.6 achou: sem módulo de bateria, valor antigo
  exibido como atual após desconectar, espontânea sobrescrevendo a
  UI sem validar vendor/característica, payload inválido apagando
  leitura boa, leitura só no diagnóstico manual.

## O que mudou
- Novo `Features/BatteryMonitor.swift` puro/testável (relógio
  injetado): left/right/case, percent Int?, lastUpdated, source
  (diagnostic/periodic/spontaneous/manual), availability
  (unknown/unavailable/stale/confirmed), confidence (estojo
  confirmed, E/D hypothesis).
- Aceitação estrita: vendor 000A, característica 1102, comando
  8306/8307/8323, payload de 2 bytes, status == 00, valor 0–100,
  sessão atual, sem pacote fora de ordem. Rejeição preserva a
  leitura boa e registra o bruto no log.
- `BLEManager.handle()`: bateria valida antes de sobrescrever
  `observed`; espontânea válida atualiza com source=spontaneous e
  log honesto; firmware S22 só confirma com vendor/característica
  corretos.
- Sessão/frescor: desconectar → stale imediato; reconectar →
  continua stale até nova leitura; >3 min sem leitura conectado →
  stale; timeout/erro sem leitura válida na sessão → unavailable;
  nunca lido → unknown. UI: % só confirmado; stale esmaecido com
  horário; unknown/unavailable = "Indisponível".
- Atualização: ao ficar ready lê firmware + 3 baterias (GETs já
  validados), polling de 90s só em primeiro plano e fila ociosa
  (para em background/desconexão), botão "Atualizar bateria".
  Nenhum comando novo/escrita desconhecida; FF12/FF14/FF15 nunca
  escritos; demais controles bloqueados; modo jogo fora da UI.

## Testes
- Swift `BatteryMonitorTests` (11): 0/100/estojo, 101, payload
  1/3 bytes, status≠0, vendor/característica errados, inválido
  preserva anterior, ausente unknown, timeout unavailable,
  repetidas, fora de ordem, sessão antiga, desconexão/reconexão
  stale, stale por relógio, espontânea válida.
- Validador Python espelhado: 45/45 local. Swift só o CI prova;
  compilar não prova funcionamento no fone.

## Roteiro de teste no hardware
1. Instalar por cima, conectar: bateria deve aparecer sem rodar o
   diagnóstico manual (leitura automática ao conectar).
2. Desconectar: valores viram desatualizados (esmaecidos + horário).
3. Reconectar: continuam desatualizados até a nova leitura chegar.
4. Botão "Atualizar bateria" e log TX/RX conferindo os GETs.
