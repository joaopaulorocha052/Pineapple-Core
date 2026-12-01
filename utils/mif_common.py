"""Leitura e escrita de imagens de memoria (.mif e programa.bin.txt).

Usado por build_hd.py e build_bios.py.
"""
import re

WORD_BITS = 32

_RADIX = {"BIN": 2, "HEX": 16, "OCT": 8, "DEC": 10, "UNS": 10}


class ImageError(Exception):
    pass


def _parse_int(text, radix, what, src):
    try:
        return int(text, _RADIX[radix])
    except (ValueError, KeyError):
        raise ImageError(f"{src}: {what} invalido '{text}' (radix {radix})")


def read_bin_txt(path):
    """programa.bin.txt do pinecc: uma palavra binaria de 32 bits por linha."""
    words = []
    with open(path) as f:
        for n, line in enumerate(f, 1):
            line = line.strip()
            if not line:
                continue
            if len(line) != WORD_BITS or set(line) - {"0", "1"}:
                raise ImageError(f"{path}:{n}: esperado {WORD_BITS} bits, encontrado '{line}'")
            words.append(int(line, 2))
    return words


def read_mif(path):
    """Le um .mif e devolve a lista de palavras ate a ultima palavra nao nula.

    Faixas '[a..b] : v;' com v != 0 tambem sao expandidas. O preenchimento com
    zeros no fim nao conta como parte do programa.
    """
    with open(path) as f:
        text = f.read()
    text = re.sub(r"--[^\n]*", "", text)          # comentarios '--'
    text = re.sub(r"%[^%]*%", "", text)           # comentarios '% ... %'

    def header(name, default):
        m = re.search(rf"{name}\s*=\s*(\w+)\s*;", text, re.I)
        return m.group(1).upper() if m else default

    addr_radix = header("ADDRESS_RADIX", "HEX")
    data_radix = header("DATA_RADIX", "HEX")
    m = re.search(r"CONTENT\s+BEGIN(.*?)END\s*;", text, re.S | re.I)
    if not m:
        raise ImageError(f"{path}: bloco CONTENT BEGIN ... END; nao encontrado")

    mem = {}
    for entry in m.group(1).split(";"):
        entry = entry.strip()
        if not entry:
            continue
        if ":" not in entry:
            raise ImageError(f"{path}: entrada invalida '{entry}'")
        addr_txt, data_txt = (s.strip() for s in entry.split(":", 1))
        value = _parse_int(data_txt, data_radix, "dado", path)
        rng = re.fullmatch(r"\[\s*(\w+)\s*\.\.\s*(\w+)\s*\]", addr_txt)
        if rng:
            lo = _parse_int(rng.group(1), addr_radix, "endereco", path)
            hi = _parse_int(rng.group(2), addr_radix, "endereco", path)
            addrs = range(lo, hi + 1)
        else:
            addrs = [_parse_int(addr_txt, addr_radix, "endereco", path)]
        for a in addrs:
            mem[a] = value

    last = max((a for a, v in mem.items() if v != 0), default=-1)
    return [mem.get(a, 0) for a in range(last + 1)]


def read_image(path):
    """Aceita .mif ou o .bin.txt do compilador (decidido pela extensao)."""
    if path.lower().endswith(".mif"):
        return read_mif(path)
    return read_bin_txt(path)


def write_mif(path, mem, depth, address_radix="DEC", comments=None):
    """Grava 'mem' (lista de inteiros, len <= depth) como .mif com DATA_RADIX=BIN.

    Sequencias de zeros sao compactadas em faixas [a..b]. 'comments' e um
    dicionario {endereco: texto} gravado como comentario antes da palavra.
    """
    if len(mem) > depth:
        raise ImageError(f"imagem com {len(mem)} palavras nao cabe em DEPTH = {depth}")
    mem = list(mem) + [0] * (depth - len(mem))
    comments = comments or {}
    zero = "0" * WORD_BITS
    with open(path, "w") as f:
        f.write(f"DEPTH = {depth};\nWIDTH = {WORD_BITS};\n")
        f.write(f"ADDRESS_RADIX = {address_radix};\nDATA_RADIX = BIN;\n")
        f.write("CONTENT\nBEGIN\n")
        a = 0
        while a < depth:
            if a in comments:
                f.write(f"-- {comments[a]}\n")
            if mem[a] == 0:
                b = a
                while b + 1 < depth and mem[b + 1] == 0 and (b + 1) not in comments:
                    b += 1
                if b > a:
                    f.write(f" [{a}..{b}] : {zero};\n")
                    a = b + 1
                    continue
            f.write(f" {a} : {mem[a]:0{WORD_BITS}b};\n")
            a += 1
        f.write("END;\n")
