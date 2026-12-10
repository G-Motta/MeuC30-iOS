# Etapa 2 — Nothing UI (v0.3.1, build 12)

ANC e EQ reformulados no sistema visual da Etapa 1, com a limpeza
de códigos/textos técnicos pedida pelo Gabriel e o ícone escolhido
por ele. Nome exibido do app: **Nothing X** (bundle id mantido,
`com.gabriel.meuc30`, para instalar por cima).

## O que mudou

- **Ícone**: imagem enviada pelo Gabriel (fundo branco, X
  preto/cinza, ponto vermelho), ampliada de 512 para 1024 sem
  redesenho. Mesmo mecanismo da Etapa 1 (`.b64` + `preGenCommand`,
  slot `universal`/`ios`).
- **Limpeza em todas as telas normais**: nenhum código técnico
  visível — sem nome BLE do fone, sem string completa de firmware
  (só `v0.7.5`), sem subtítulo de scan/sinal, sem códigos de cena,
  sem textos de releitura, sem badges. Códigos ficam só no
  diagnóstico escondido. Estados em microcopy curta: Conectado,
  Desconectado, Aplicando…, Enviado, Alterado, Falhou,
  Indisponível. Na lista de procura, o alvo conhecido aparece
  como "C30".
- **ANC**: modos Normal/ANC/Transparência como chips retos de
  largura total (selecionado branco com texto preto — corrigido o
  branco-sobre-branco). Cenas com nome: Interno, Externo,
  Trânsito, Adaptativo.
- **EQ**: presets como chips, bandas mono com snap de 0,5 dB,
  marcas de 1 dB, valor numérico e destaque da banda ativa
  preservados; ações Restaurar/Aplicar em botões retos; estado
  curto e honesto ("Enviado", nunca "confirmado" — não há leitura
  de EQ).
- **Controles**: só limpeza de textos técnicos; redesign e
  remoção do dois aparelhos são a Etapa 3.

## Nomes das cenas ANC — mapeamento a confirmar

O print do app oficial enviado pelo Gabriel lista Interno,
Externo, Trânsito (selecionado) e Adaptativo, enquanto o Meu C30
mostrava a cena correspondente ativa. Pela ordem das listas, o
mapeamento adotado é 12=Interno, 13=Externo, 14=Trânsito,
11=Adaptativo. **Ainda falta o diferencial** (selecionar cada cena
no app oficial e comparar a leitura) para confirmar cada nome.

O envio de Interno/Externo/Trânsito já estava validado no
hardware. **Adaptativo não envia nesta etapa**: o envio dessa cena
nunca foi testado e pode envolver outro comando; ele aparece só
como estado quando ativo, desabilitado.

## Preservação

Nenhuma mudança em `Bluetooth/`, `Features/` ou `Protocol/`:
mesmos comandos, bindings e confirmação por releitura. A UI apenas
traduz os estados existentes para microcopy curta. Subviews
pequenas mantidas (histórico de type-check no CI) e varredura por
APIs iOS 17+ limpa (target iOS 16).

Compilar/testar não prova funcionamento no fone: a validação
visual e funcional é do Gabriel no iPhone.
