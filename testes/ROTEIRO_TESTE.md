# Roteiro de teste: preempção, header do HD e status no LCD

Teste em placa (DE2-115) do branch `preempcao`. Os valores esperados
abaixo vieram do simulador `utils/pinesim.py` rodando exatamente esta
sessão, com o timer igual ao do hardware (quantum de 500 instruções).

## 0. Arquivos

| Arquivo | Conteúdo |
|---|---|
| `BIOS.mif` (raiz) | BIOS + kernel (despachante, saída, tratador de IRQ) + tabela de saltos em 0x11FD–0x11FF |
| `HD.mif` (raiz) | SO em 0x3000 e 5 processos com header (nome e tamanho) |
| `BIOS.mif.antes_preempcao`, `HD.mif.antes_preempcao` | backup das imagens anteriores |
| `testes/*.c` | fontes dos processos de teste |
| `testes/build/` | saída do `build_images.sh` (binários comentados de cada programa) |

Processos no HD:

| pid | nome | programa | entrada | saída esperada |
|---|---|---|---|---|
| 0 | FIB | `fib.c` | n | fib(n) |
| 1 | GCD | `gcd.c` | x, y | mdc(x, y) |
| 2 | F15 | `f15.c` | nenhuma | 610 (longo, ~10 s sozinho) |
| 3 | SUM | `sum.c` | nenhuma | 40425 (curto) |
| 4 | F12 | `f12.c` | nenhuma | 144 (médio) |
| 5–9 | vazio | | | slot ignorado pelo SO |

Para regenerar:
`utils/build_images.sh testes/build testes/fib.c testes/gcd.c testes/f15.c testes/sum.c testes/f12.c`
e copiar `testes/build/BIOS.mif` e `testes/build/HD.mif` para a raiz.

## 1. Compilação no Quartus

1. Os arquivos novos `rtl/core/rom_dp.v` e `rtl/core/status_display.v` já
   estão em `Pineapple-Core.qsf` e `Pinapple-Core_DEBUG.qsf`.
2. Rode **Analysis & Synthesis** e confira:
   - não há erros em `status_display.v`, `LCD_CONTROLLER.v`, `rom_dp.v`,
     `Processador.v` e `TopLevel.v`. Nenhum desses arquivos passou por uma
     ferramenta de HDL antes deste teste;
   - não há aviso de latch inferido (`Warning (10240) ... inferring
     latch(es)`) em `status_display`;
   - em *Analysis & Synthesis → RAM Summary*, `u_hd` aparece como **ROM
     dual-port** de 8192×32 com `HD.mif`, e `u_bios` como ROM de 512×32
     com `BIOS.mif`.
3. Rode a compilação completa e grave o `.sof`.
4. Para trocar só os `.mif` depois, basta *Processing → Update Memory
   Initialization File* seguido do *Assembler*, sem recompilar tudo.

## 2. Controles da placa

| Chave | Função |
|---|---|
| SW0 | habilita o clock da CPU (deixe **para cima**) |
| SW1 | reset da CPU e do status (**cima** = reset, **baixo** = rodando) |
| SW2 | ENTER: o pulso acontece quando a chave **desce**. Deixe-a em cima e, para dar ENTER, desça e suba de novo |
| SW3–SW9 | valor de entrada: SW3=64, SW4=32, SW5=16, SW6=8, SW7=4, SW8=2, SW9=1 |
| SW10 | reset do LCD (deixe **para baixo**) |

- **7 segmentos:** mostram o valor das chaves SW3–SW9 em decimal. Use-os
  para conferir o número antes de dar ENTER.
- **LEDR0–LEDR9:** o LEDR *i* fica aceso enquanto o processo *i* executa.
- **Entrada:** o valor é lido logo depois do ENTER. Monte o número antes
  e só mexa nas chaves depois que a tela mudar.
- **Saída:** toda saída para a CPU até o próximo ENTER (o LCD mostra `SAIDA`).

Valores usados no roteiro:

| Valor | Chaves em cima |
|---|---|
| 0 | nenhuma |
| 1 | SW9 |
| 2 | SW8 |
| 3 | SW8, SW9 |
| 4 | SW7 |
| 7 | SW7, SW8, SW9 |
| 10 | SW6, SW8 |
| 11 | SW6, SW8, SW9 |
| 15 | SW6, SW7, SW8, SW9 |
| 18 | SW5, SW8 |
| 48 | SW4, SW5 |

O shell do SO: **0–9** carrega o processo, **10** executa os carregados
em round-robin até todos terminarem, **11** encerra.

## 3. Preparação

1. SW0 em cima, SW1 em cima (reset), **SW2 em cima**, SW3–SW9 em baixo,
   SW10 em baixo.
   Se o SW2 estiver em baixo ao soltar o reset, o SO recebe um ENTER falso.
2. Grave o `.sof`.
3. Desça o SW1.

Os tempos abaixo são o tempo de CPU a 10 kHz, sem contar o tempo que
você leva para dar cada ENTER.

## 4. Cenários

Faça tudo em sequência, sem reset entre os cenários.

### A. Boot (cerca de 4 s)
A BIOS copia as 1024 palavras do SO, o que leva uns 4 s. Esperado:
```
|SO      MENU    |
|OUT:            |
```
LEDs vermelhos apagados.
**Valida:** BIOS, carga do SO, LCD e status em modo SO.

### B. Slot vazio
Entre **7** e ENTER. A tela continua `SO MENU` e nenhum LED acende.
**Valida:** o SO lê o tamanho 0 no header e recusa carregar.

### C. Um processo, sem disputa
1. **0**, ENTER: carrega o FIB. A tela continua em `SO MENU` (cerca de
   0,6 s de cópia).
2. **10**, ENTER: executa.
   ```
   |P0 FIB  INPUT   |      LEDR0 aceso
   |OUT:            |
   ```
   **Valida:** despachante, nome lido do header pelo porto B e INPUT pelo halt.
3. **10**, ENTER (n = 10). Após cerca de 1 s:
   ```
   |P0 FIB  SAIDA   |
   |OUT FIB:      55|
   ```
4. ENTER: o processo termina e a tela volta a `SO MENU`, mantendo
   `OUT FIB:      55`. LEDR0 apaga.
   **Valida:** saída de processo pelo stub do kernel e retorno ao SO.

### D. Preempção com entrada (o teste principal)
1. **0**, ENTER e depois **1**, ENTER: carrega FIB e GCD.
2. **10**, ENTER: executa.
3. Tela `P0 FIB  INPUT`. Entre **15**, ENTER.
4. Logo em seguida (o FIB foi preemptado): `P1 GCD  INPUT` com LEDR1
   aceso. Entre **48**, ENTER. A tela continua em GCD INPUT; entre
   **18**, ENTER.
5. Esperado: **o GCD termina primeiro**, mesmo tendo sido carregado depois:
   ```
   |P1 GCD  SAIDA   |
   |OUT GCD:       6|
   ```
6. ENTER. O FIB continua sozinho com LEDR0 aceso. Após cerca de **12 s**:
   ```
   |P0 FIB  SAIDA   |
   |OUT FIB:     610|
   ```
7. ENTER e a tela volta a `SO MENU`.

**Valida:** timer, tratador de IRQ (salvar e restaurar contexto),
round-robin e o `input()` protegido contra preempção.
Sem preempção, a ordem seria FIB 610 e só depois GCD.

### E. Três processos sem entrada (painel de LEDs)
1. **2**, ENTER; **3**, ENTER; **4**, ENTER: carrega F15, SUM e F12.
2. **10**, ENTER.
3. Enquanto rodam, **LEDR2, LEDR3 e LEDR4 ficam acesos juntos**
   (cada um pisca a cada 50 ms). A linha 1 alterna entre os três nomes
   com `EXEC`.
4. Ordem esperada das saídas (dê ENTER após cada uma):

   | t aprox. | Tela | LEDs depois do ENTER |
   |---|---|---|
   | ~1 s | `P3 SUM  SAIDA` / `OUT SUM:   40425` | LEDR2 e LEDR4 |
   | ~4,7 s | `P4 F12  SAIDA` / `OUT F12:     144` | LEDR2 |
   | ~14 s | `P2 F15  SAIDA` / `OUT F15:     610` | nenhum |

   Os tempos contam a partir do comando 10.
5. Depois do último ENTER a tela volta a `SO MENU`.

**Valida:** 3 contextos alternando e terminando em ordem inversa à de
carga. Sem preempção, a ordem seria F15, SUM, F12.

### F. Encerrar
Entre **11** e ENTER: o SO para no HALT. Suba o SW1 para resetar.

## 5. Se algo falhar

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| LCD vazio ou com lixo | SW10 em cima, ou erro no `LCD_CONTROLLER` novo | conferir o SW10; abrir no Signal Tap `status:line1` e `lcd:state` |
| 7 segmentos ok, mas a tela nunca chega a `SO MENU` | BIOS não carregada (`BIOS.mif` errado, SW0 em baixo) | conferir o RAM Summary e o SW0 |
| `P0     INPUT` (nome vazio) ou nome trocado | porto B do HD: endereço ou latência | conferir `hd_addr` (deve ser 0x400 + pid·0x100) e `name1`/`name2` |
| C funciona e D ou E travam ou dão resultado errado | tratador de IRQ ou timer | **isolar:** recompilar com `TIMER_QUANTUM` enorme (ex.: `32'd50_000_000`) no `Processador.v`. Se então C, D e E derem as saídas na ordem "sem preempção", o problema está no timer ou no tratador |
| Um processo pede dois ENTERs para a mesma entrada | IRQ entrando dentro do `input()` | conferir `irq_take` com `config_value[1]` (Signal Tap) |
| LEDs nunca acendem | `in_proc`/`pid_now` no `status_display` | conferir `_teste_end` (PC) |
| Boot muito mais lento que ~4 s | normal se o clock não estiver a 10 kHz | conferir o `FrequencyDivider` |

Ao reportar uma falha, anote o cenário, o passo, o texto do LCD e os LEDs
acesos. Com isso dá para reproduzir no simulador:
`python3 utils/pinesim.py --bios BIOS.mif --hd HD.mif --input <sequência> --lcd`
