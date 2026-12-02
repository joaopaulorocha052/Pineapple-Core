#!/usr/bin/env bash
# Troca as imagens de memoria e regera o .sof sem recompilar o hardware
# (Update Memory Initialization File + Assembler).
#
# Uso: utils/update_mif.sh <BIOS.mif> [HD.mif] [revisao]
#   revisao padrao: Pinapple-Core_DEBUG
#   Variavel QUARTUS_BIN aponta para o bin do Quartus
#   (padrao: ~/intelFPGA_lite/20.1/quartus/bin).
# Exemplos:
#   utils/update_mif.sh testes/diag/BIOS.mif                    # BIOS de diagnostico
#   utils/update_mif.sh testes/build/BIOS.mif testes/build/HD.mif   # imagens normais
set -euo pipefail

CORE="$(cd "$(dirname "$0")/.." && pwd)"
Q="${QUARTUS_BIN:-$HOME/intelFPGA_lite/20.1/quartus/bin}"
[ $# -ge 1 ] || { echo "uso: $0 <BIOS.mif> [HD.mif] [revisao]" >&2; exit 1; }
BIOS="$(realpath "$1")"; HD="${2:-}"; REV="${3:-Pinapple-Core_DEBUG}"

cd "$CORE"
[ "$BIOS" = "$CORE/BIOS.mif" ] || cp "$BIOS" BIOS.mif
if [ -n "$HD" ]; then HD="$(realpath "$HD")"; [ "$HD" = "$CORE/HD.mif" ] || cp "$HD" HD.mif; fi

"$Q/quartus_cdb" Pineapple-Core -c "$REV" --update_mif | grep -E "Error|successful"
"$Q/quartus_asm" Pineapple-Core -c "$REV"               | grep -E "Error|successful"
echo "pronto: grave synth/$REV.sof"
