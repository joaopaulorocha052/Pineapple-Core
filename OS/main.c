/* PINE OS -- escalonador round-robin com preempcao pelo timer.
 *
 * Shell (entrada pelas chaves):
 *   0..9 : carrega o processo pid no seu slot e marca como PRONTO
 *          (slot vazio no HD, com tamanho 0, e ignorado)
 *   10   : executa os processos prontos em round-robin ate todos terminarem
 *   11   : encerra o SO
 *
 * Layout (ver Compilador/include/kernel_abi.h):
 *   slot pid no HD       : 0x3400 + pid*256  (13312)
 *                          +0 nome (3 ASCII), +1 tamanho, +2 codigo
 *   processo pid na iram : 0x0400 + pid*256  (1024)
 *   dados do processo    : 0x2600 + pid*256  (9728)
 *   PCB do processo      : 0x2400 + pid*32   (9216)
 *   saida do kernel      : 0x11FE            (4606), RA inicial do processo
 *
 * Estados do PCB: 0 livre, 1 pronto, 2 executando, 3 terminado.
 *
 * Compilar com: pinecc main.c -b 0 -d 2000 -l
 */

/* Copia o codigo do slot do HD para a iram usando o tamanho do header.
 * Retorna o tamanho copiado (0 = slot vazio, nada e carregado). */
int loadProcess(int pid){
    int i; int hdBase; int slotBase; int size;

    hdBase = 13312 + pid * 256;
    slotBase = 1024 + pid * 256;
    size = swReadRam(hdBase + 1);
    if(size == 0) return 0;

    i = 0;
    while(i < size){
        swLoadWord(hdBase + 2, i, slotBase);
        i = i + 1;
    }
    return size;
}

void initPcb(int pid, int size){
    int pcb; int i; int slotBase; int dataBase;

    pcb = 9216 + pid * 32;
    slotBase = 1024 + pid * 256;
    dataBase = 9728 + pid * 256;

    i = 0;
    while(i < 32){
        swWriteRam(pcb + i, 0);
        i = i + 1;
    }
    swWriteRam(pcb + 1, slotBase);          /* PC                */
    swWriteRam(pcb + 3, dataBase);          /* FP                */
    swWriteRam(pcb + 4, dataBase);          /* SP                */
    swWriteRam(pcb + 5, 4606);              /* RA = saida kernel */
    swWriteRam(pcb + 29, slotBase);         /* entrada           */
    swWriteRam(pcb + 30, 13312 + pid * 256);/* endereco no HD    */
    swWriteRam(pcb + 31, size);             /* tamanho           */
    swWriteRam(pcb, 1);                     /* estado = PRONTO   */
}

/* Round-robin: a cada volta, da um quantum a cada processo PRONTO.
 * swRunProcess retorna quando o processo e preemptado (volta a PRONTO)
 * ou termina (TERMINADO). Acaba quando uma volta nao encontra ninguem. */
void schedule(void){
    int pid; int active;

    active = 1;
    while(active == 1){
        active = 0;
        pid = 0;
        while(pid < 10){
            if(swReadRam(9216 + pid * 32) == 1){
                swRunProcess(pid);
                active = 1;
            }
            pid = pid + 1;
        }
    }
}

int main(void){
    int running; int sel; int size;

    running = 1;
    while(running == 1){
        sel = input();
        if(sel < 10){
            size = loadProcess(sel);
            if(size > 0){
                initPcb(sel, size);
            }
        }
        if(sel == 10){
            schedule();
        }
        if(sel == 11){
            running = 0;
        }
    }
}
