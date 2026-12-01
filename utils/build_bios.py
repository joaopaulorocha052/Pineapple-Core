#!/usr/bin/env python3
"""Monta o BIOS.mif com DEPTH = 512 (tamanho real da BIOS ROM).

A BIOS ROM ocupa 0x1000-0x11FF no espaco de fetch. A ultima palavra (indice
511, endereco 0x11FF) e o vetor de interrupcao, e por isso a imagem precisa
ter as 512 palavras.

Com a BIOS compilada com -k, o pinecc ja entrega as 512 palavras, com o
kernel e a tabela de saltos (0x11FD-0x11FF) no fim; o script so valida.
Sem -k, a imagem e completada com zeros e o vetor pode ser gravado com --set.

Uso:
    python3 build_bios.py -o BIOS.mif programa.bin.txt [--set 511=<32 bits>]

--set IDX=VALOR grava uma palavra fixa. IDX e decimal ou 0x...; VALOR e uma
string de 32 bits ou 0x... (hex). Gravar por cima do codigo da BIOS e erro.
"""
import argparse
import sys

from mif_common import WORD_BITS, ImageError, read_image, write_mif

BIOS_DEPTH = 512
IRQ_VECTOR_INDEX = BIOS_DEPTH - 1     # 0x11FF


def parse_set(text):
    try:
        idx_txt, val_txt = text.split("=", 1)
        idx = int(idx_txt, 0)
        if val_txt.lower().startswith("0x"):
            val = int(val_txt, 16)
        elif len(val_txt) == WORD_BITS and not set(val_txt) - {"0", "1"}:
            val = int(val_txt, 2)
        else:
            raise ValueError
    except ValueError:
        raise argparse.ArgumentTypeError(f"--set invalido '{text}' (use IDX=<32 bits> ou IDX=0x...)")
    if not 0 <= idx < BIOS_DEPTH or not 0 <= val < 2 ** WORD_BITS:
        raise argparse.ArgumentTypeError(f"--set fora da faixa '{text}'")
    return idx, val


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-o", "--output", default="BIOS.mif")
    ap.add_argument("bios_image")
    ap.add_argument("--set", type=parse_set, action="append", default=[], metavar="IDX=VALOR")
    args = ap.parse_args()

    try:
        code = read_image(args.bios_image)
        if len(code) > BIOS_DEPTH:
            raise ImageError(f"BIOS com {len(code)} palavras nao cabe na ROM ({BIOS_DEPTH})")
        has_kernel = len(code) == BIOS_DEPTH and code[IRQ_VECTOR_INDEX] != 0
        mem = code + [0] * (BIOS_DEPTH - len(code))
        comments = {0: f"BIOS: {args.bios_image} ({len(code)} palavras)"}
        for idx, val in args.set:
            if idx < len(code):
                raise ImageError(f"--set {idx}: sobrescreveria o codigo da BIOS (0..{len(code) - 1})")
            mem[idx] = val
            comments[idx] = "vetor de interrupcao" if idx == IRQ_VECTOR_INDEX else "palavra fixa (--set)"
        write_mif(args.output, mem, BIOS_DEPTH, address_radix="DEC", comments=comments)
    except (ImageError, OSError) as e:
        sys.exit(f"erro: {e}")

    print(f"{args.output}: {len(code)} palavras, DEPTH = {BIOS_DEPTH}, "
          f"{len(args.set)} palavra(s) fixa(s), "
          + ("kernel e tabela de saltos presentes" if has_kernel or args.set else
             "SEM vetor de interrupcao (compile a BIOS com -k)"))


if __name__ == "__main__":
    main()
