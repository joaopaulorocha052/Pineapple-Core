#!/usr/bin/env python3
"""Simulador em nivel de instrucao da maquina PINE (1 instrucao por ciclo).

Reproduz a semantica do RTL atual (Processador.v, pc.v, ULA.v, IO.v, timer.v):
  - PC de 13 bits, reset em 0x1000 (BIOS ROM, 512 palavras)
  - fetch: PC[12]=1 -> BIOS ROM, senao iram (4096 palavras)
  - LW: 0x3000-0x4FFF le o HD; qualquer outro endereco le a DRAM no indice
        (addr - 0x2000) & 0xFFF (mesmo comportamento do hardware)
  - SW: < 0x1000 escreve na iram, 0x2000-0x2FFF na DRAM, resto e ignorado
  - imediato de 16 bits com extensao de ZEROS (SignExtend.v)
  - comparacoes da ULA sem sinal (wires de 32 bits)
  - opcode desconhecido (inclusive HALT) para o PC para sempre
  - input(): R3[1]=1 consome o proximo valor de --input (o "ENTER")
  - output: cada escrita em R1 e registrada
  - timer (--quantum N, padrao 500 como no Processador.v; --no-timer desliga):
        conta so com PC em 0x400-0xFFF e zera fora dessa regiao; a IRQ fica
        pendente com R3[1]=1 (dentro de input()); na IRQ a instrucao e
        descartada, R27 <- PC e PC <- 0x11FF

  - --lcd: emula o status_display.v e mostra o LCD 16x2 a cada momento
        estavel (esperando input e logo apos cada output)

Uso:
  python3 pinesim.py --bios BIOS.mif --hd HD.mif --input 0,11 [--trace] [--pcb] [--lcd]
"""
import argparse
import sys

from mif_common import read_mif

MASK32 = 0xFFFFFFFF
BIOS_BASE = 0x1000
IRQ_VECTOR = 0x11FF
PCB_BASE, PCB_WORDS, MAX_PROCESSES = 0x2400, 32, 10
STATE_NAMES = {0: "livre", 1: "pronto", 2: "executando", 3: "terminado"}

ALU = {
    0: lambda a, b: a + b, 1: lambda a, b: a - b, 2: lambda a, b: a * b,
    3: lambda a, b: a // b if b else 0,
    5: lambda a, b: int(bool(a) and bool(b)), 6: lambda a, b: int(bool(a) or bool(b)),
    7: lambda a, b: int(a == b), 8: lambda a, b: int(a != b),
    9: lambda a, b: int(a > b), 10: lambda a, b: int(a >= b),
    11: lambda a, b: int(a < b), 12: lambda a, b: int(a <= b),
}
R_NAMES = {0: "ADD", 1: "SUB", 2: "MULT", 3: "DIV", 5: "AND", 6: "OR", 7: "EQ", 8: "NEQ",
           9: "GT", 10: "GTE", 11: "LT", 12: "LTE"}


def disasm(w):
    op, rs, rt, rd, fn, imm = w >> 26, (w >> 21) & 31, (w >> 16) & 31, (w >> 11) & 31, w & 63, w & 0xFFFF
    if w == 0:
        return "NOP"
    if op == 0:
        return f"{R_NAMES.get(fn & 31, '?')} R{rd}, R{rs}, R{rt}"
    if op == 1:
        return f"JUMP 0x{w & 0x3FFFFFF:X}"
    if op == 2:
        return f"JR R{w & 31}"
    if op == 3:
        return f"BEQ R{rs}, R{rt}, 0x{imm:X}"
    if op == 4:
        return f"JAL 0x{w & 0x3FFFFFF:X}"
    if op == 5:
        return f"LW R{rs}, {imm}(R{rt})"
    if op == 6:
        return f"SW R{rs}, {imm}(R{rt})"
    if op == 0x0A:
        return f"ADDI R{rt}, R{rs}, {imm}"
    if op == 0x0B:
        return f"SUBI R{rt}, R{rs}, {imm}"
    return "HALT" if op == 0x3F else f"?? op={op}"


class Pine:
    def __init__(self, bios, hd, inputs, quantum=None, trace=False, lcd=False):
        self.bios = (bios + [0] * 512)[:512]
        self.hd = (hd + [0] * 8192)[:8192]
        self.iram = [0] * 4096
        self.dram = [0] * 4096
        self.r = [0] * 32
        self.pc = BIOS_BASE
        self.inputs = list(inputs)
        self.switches = 0
        self.input_done = False
        self.outputs = []
        self.quantum = quantum
        self.t_count, self.t_flag = 0, False
        self.irqs = 0
        self.cycles = 0
        self.trace = trace
        self.stop_reason = None
        # status_display.v
        self.lcd = lcd
        self.lcd_log = []
        self.last_pid, self.last_valid = 0, False
        self.out_pid, self.out_is_proc, self.out_valid = 0, False, False

    # ------------------------------------------------------------------
    # Emulacao do status_display.v
    @staticmethod
    def in_proc(pc):
        return 0x400 <= pc < 0x1000

    def name(self, pid):
        w = self.hd[0x400 + pid * 0x100]
        return "".join(chr(c) if 0x20 <= c < 0x7F else " "
                       for c in ((w >> 16) & 255, (w >> 8) & 255, w & 255))

    def lcd_lines(self, pc, wait_input, wait_output):
        in_proc, in_os = self.in_proc(pc), pc < 0x400
        pid_now = ((pc >> 8) & 15) - 4
        pid1 = self.out_pid if wait_output else (pid_now if in_proc else self.last_pid)
        prefix = f"P{pid1} {self.name(pid1)}  "
        if wait_input and in_os:
            l1 = "SO      MENU    "
        elif wait_input and in_proc:
            l1 = prefix + "INPUT   "
        elif wait_output:
            l1 = (prefix if self.out_is_proc else "SO      ") + "SAIDA   "
        elif in_proc or self.last_valid:
            l1 = prefix + "EXEC    "
        else:
            l1 = "SO      EXEC    "
        num = f"{self.r[1] % 10**8:>8}"
        if not self.out_valid:
            l2 = "OUT:" + " " * 12
        elif self.out_is_proc:
            l2 = f"OUT {self.name(self.out_pid)}:{num}"
        else:
            l2 = "OUT SO :" + num
        return l1, l2

    def show_lcd(self, pc, wait_input, wait_output, event):
        l1, l2 = self.lcd_lines(pc, wait_input, wait_output)
        self.lcd_log.append((l1, l2))
        if self.lcd:
            print(f"  +----------------+\n  |{l1}|  {event}\n  |{l2}|\n  +----------------+")

    # ------------------------------------------------------------------
    def fetch(self, pc):
        return self.bios[pc & 0x1FF] if pc & 0x1000 else self.iram[pc & 0xFFF]

    def load(self, a):
        if 0x3000 <= a < 0x5000:
            return self.hd[a - 0x3000]
        return self.dram[(a - 0x2000) & 0xFFF]

    def store(self, a, v):
        if a < 0x1000:
            self.iram[a] = v
        elif 0x2000 <= a < 0x3000:
            self.dram[a - 0x2000] = v

    def write_reg(self, d, v):
        self.r[d] = v & MASK32
        if d == 1:
            self.outputs.append(self.r[1])
            self.out_pid, self.out_is_proc = ((self.pc >> 8) & 15) - 4, self.in_proc(self.pc)
            self.out_valid = True
            self.show_lcd(self.pc, False, True, f"<- output {self.r[1]} (espera ENTER)")
            if self.trace:
                print(f"    >>> output {self.r[1]}")

    # ------------------------------------------------------------------
    def timer_enabled(self, pc):
        return 0x400 <= pc < 0x1000

    def step(self):
        pc = self.pc
        w = self.fetch(pc)
        self.r[2] = self.switches

        if self.in_proc(pc):
            self.last_pid, self.last_valid = ((pc >> 8) & 15) - 4, True

        # input(): ADDI R3,2 -> a CPU para no NOP ate o ENTER
        if self.r[3] & 2 and not self.input_done:
            if pc < 0x400:
                self.last_valid = False          # de volta ao menu do SO
            self.show_lcd(pc, True, False,
                          f"<- espera input ({self.inputs[0] if self.inputs else 'fim'})")
            if not self.inputs:
                self.stop_reason = f"aguardando input em PC=0x{pc:04X}"
                return False
            self.switches = self.inputs.pop(0)
            self.r[2] = self.switches
            self.input_done = True
            if self.trace:
                print(f"    <<< input {self.switches}")
        elif not self.r[3] & 2:
            self.input_done = False

        region = self.timer_enabled(pc)
        irq = (self.quantum is not None and self.t_flag and region
               and not self.r[3] & 2)
        if self.quantum is not None:              # timer.v (borda do mesmo ciclo)
            if irq or not region:                 # clear(irq_take | ~in_process_region)
                self.t_count, self.t_flag = 0, False
            elif not self.t_flag:
                if self.t_count == self.quantum - 1:
                    self.t_flag = True
                else:
                    self.t_count += 1

        self.cycles += 1
        if irq:
            self.irqs += 1
            if self.trace:
                print(f"{pc:04X}: *** IRQ (instrucao descartada) R27 <- 0x{pc:04X}")
            self.r[27] = pc
            self.pc = IRQ_VECTOR
            return True

        if self.trace:
            print(f"{pc:04X}: {disasm(w)}")

        op, rs, rt, rd = w >> 26, (w >> 21) & 31, (w >> 16) & 31, (w >> 11) & 31
        imm = w & 0xFFFF
        R = lambda n: 0 if n == 0 else self.r[n]
        nxt = (pc + 1) & 0x1FFF

        if op == 0:
            fn = w & 31
            self.write_reg(rd, ALU.get(fn, lambda a, b: 0)(R(rs), R(rt)))
        elif op == 1:
            nxt = w & 0x1FFF
        elif op == 2:
            nxt = R(w & 31) & 0x1FFF
        elif op == 3:
            if R(rs) == R(rt):
                nxt = imm & 0x1FFF
        elif op == 4:
            self.write_reg(31, pc + 1)
            nxt = w & 0x1FFF
        elif op == 5:
            self.write_reg(rs, self.load((R(rt) + imm) & MASK32))
        elif op == 6:
            self.store((R(rt) + imm) & MASK32, R(rs))
        elif op == 0x0A:
            self.write_reg(rt, R(rs) + imm)
        elif op == 0x0B:
            self.write_reg(rt, R(rs) - imm)
        else:
            self.stop_reason = f"HALT em PC=0x{pc:04X}"
            return False
        self.r[0] = 0
        self.pc = nxt
        return True

    def run(self, max_cycles):
        while self.cycles < max_cycles:
            if not self.step():
                return
        self.stop_reason = f"limite de {max_cycles} ciclos (PC=0x{self.pc:04X})"

    def pcb(self, pid):
        return self.dram[PCB_BASE - 0x2000 + pid * PCB_WORDS:][:PCB_WORDS]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--bios", required=True)
    ap.add_argument("--hd", required=True)
    ap.add_argument("--input", default="", help="valores separados por virgula")
    ap.add_argument("--quantum", type=int, default=500, help="MAX_COUNT do timer (padrao 500)")
    ap.add_argument("--no-timer", action="store_true", help="desliga o timer")
    ap.add_argument("--max-cycles", type=int, default=5_000_000)
    ap.add_argument("--trace", action="store_true")
    ap.add_argument("--pcb", action="store_true", help="mostra os PCBs no fim")
    ap.add_argument("--lcd", action="store_true", help="mostra o LCD nos momentos estaveis")
    a = ap.parse_args()

    inputs = [int(x, 0) for x in a.input.split(",") if x.strip()]
    m = Pine(read_mif(a.bios), read_mif(a.hd), inputs, None if a.no_timer else a.quantum, a.trace, a.lcd)
    m.run(a.max_cycles)

    print(f"parou: {m.stop_reason}")
    print(f"ciclos: {m.cycles}   IRQs: {m.irqs}")
    print(f"saidas: {m.outputs}")
    if a.pcb:
        for pid in range(MAX_PROCESSES):
            p = m.pcb(pid)
            if any(p):
                print(f"PCB {pid}: estado={STATE_NAMES.get(p[0], p[0])} PC=0x{p[1]:04X} "
                      f"FP=0x{p[3]:04X} SP=0x{p[4]:04X} RA=0x{p[5]:04X}")


if __name__ == "__main__":
    main()
