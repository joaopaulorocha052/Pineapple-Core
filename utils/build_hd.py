#!/usr/bin/env python3
"""Monta o HD.mif com o SO e ate 10 processos em slots fixos.

Layout do HD (8192 palavras, mapeado em 0x3000 no espaco de load):
    palavra 0x000            : SO           (ate 1024 palavras)
    palavra 0x400 + pid*0x100: processo pid (ate 256 palavras)

Cada processo pid deve ser compilado com:
    pinecc prog.c -b <0x400 + pid*0x100> -d <0x2600 + pid*0x100> -r

Uso:
    python3 build_hd.py -o HD.mif OS.(mif|bin.txt) proc0 [proc1 ... proc9]
"""
import argparse
import sys

from mif_common import ImageError, read_image, write_mif

HD_DEPTH = 8192
HD_LOAD_BASE = 0x3000      # endereco do HD no espaco de load/store

OS_MAX_WORDS = 1024
SLOT_BASE = 0x400          # primeiro slot (no HD e na iram)
SLOT_WORDS = 0x100         # 256 palavras de codigo por processo
DATA_BASE = 0x2600         # dados do processo 0 na DRAM
DATA_WORDS = 0x100         # 256 palavras de dados por processo
MAX_PROCESSES = 10


def slot_layout(pid):
    """(endereco no HD, -b, -d) do processo pid."""
    off = SLOT_BASE + pid * SLOT_WORDS
    return off, off, DATA_BASE + pid * DATA_WORDS


def build(os_path, proc_paths):
    if len(proc_paths) > MAX_PROCESSES:
        raise ImageError(f"{len(proc_paths)} processos; o maximo e {MAX_PROCESSES}")

    mem = [0] * HD_DEPTH
    comments = {}

    os_words = read_image(os_path)
    if len(os_words) > OS_MAX_WORDS:
        raise ImageError(f"{os_path}: SO com {len(os_words)} palavras (maximo {OS_MAX_WORDS})")
    mem[:len(os_words)] = os_words
    comments[0] = f"SO: {os_path} ({len(os_words)} palavras)"

    table = []
    for pid, path in enumerate(proc_paths):
        words = read_image(path)
        if len(words) > SLOT_WORDS:
            raise ImageError(f"{path}: processo {pid} com {len(words)} palavras (maximo {SLOT_WORDS})")
        off, b, d = slot_layout(pid)
        mem[off:off + len(words)] = words
        comments[off] = f"processo {pid}: {path} ({len(words)} palavras)"
        table.append((pid, path, len(words), off, b, d))

    return mem, comments, len(os_words), table


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-o", "--output", default="HD.mif")
    ap.add_argument("os_image")
    ap.add_argument("processes", nargs="*")
    args = ap.parse_args()

    try:
        mem, comments, os_len, table = build(args.os_image, args.processes)
        write_mif(args.output, mem, HD_DEPTH, address_radix="UNS", comments=comments)
    except (ImageError, OSError) as e:
        sys.exit(f"erro: {e}")

    print(f"{args.output}: SO com {os_len} palavras em 0x{HD_LOAD_BASE:04X}")
    print(f"{'pid':>3}  {'palavras':>8}  {'end. HD':>8}  flags de compilacao   arquivo")
    for pid, path, n, off, b, d in table:
        print(f"{pid:>3}  {n:>8}  0x{HD_LOAD_BASE + off:04X}    -b {b:X} -d {d:X} -r   {path}")


if __name__ == "__main__":
    main()
