#!/usr/bin/env bash
# Compila BIOS (com kernel), SO e ate 10 processos e monta BIOS.mif e HD.mif.
#
# Uso: utils/build_images.sh <dir_saida> proc0.c [proc1.c ... proc9.c]
#   O processo i e compilado com -b 0x400+i*0x100 -d 0x2600+i*0x100 -r.
#   O nome no header do HD sao as 3 primeiras letras do arquivo .c.
#   Variavel PINECC permite trocar o compilador (padrao: ../Compilador/build/pinecc).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
CORE="$(dirname "$HERE")"
PINECC="${PINECC:-$CORE/../Compilador/build/pinecc}"

[ $# -ge 1 ] || { echo "uso: $0 <dir_saida> proc0.c [proc1.c ...]" >&2; exit 1; }
OUT="$1"; shift
[ $# -le 10 ] || { echo "erro: no maximo 10 processos" >&2; exit 1; }
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"

compile() {   # compile <nome> <fonte.c> <flags...>
    local dir="$OUT/build/$1" src; src="$(realpath "$2")"; shift 2
    mkdir -p "$dir"
    ( cd "$dir" && "$PINECC" "$src" "$@" > pinecc.log 2>&1 ) \
        || { echo "erro ao compilar $src (ver $dir/pinecc.log)" >&2; exit 1; }
    echo "  $(basename "$src") -> $(wc -l < "$dir/programa.bin.txt") palavras  [$*]"
}

echo "compilando:"
compile bios "$CORE/BIOS/BIOS.c" -b 1000 -d 2000 -l -k
compile os   "$CORE/OS/main.c"   -b 0    -d 2000 -l
procs=()
i=0
for src in "$@"; do
    compile "p$i" "$src" -b "$(printf %X $((0x400 + i * 0x100)))" \
                         -d "$(printf %X $((0x2600 + i * 0x100)))" -r
    name="$(basename "$src" .c | tr -cd '[:alnum:]' | cut -c1-3 | tr '[:lower:]' '[:upper:]')"
    procs+=("$OUT/build/p$i/programa.bin.txt:$name")
    i=$((i + 1))
done

echo "montando imagens:"
python3 "$HERE/build_bios.py" -o "$OUT/BIOS.mif" "$OUT/build/bios/programa.bin.txt"
python3 "$HERE/build_hd.py"   -o "$OUT/HD.mif"   "$OUT/build/os/programa.bin.txt" "${procs[@]}"
