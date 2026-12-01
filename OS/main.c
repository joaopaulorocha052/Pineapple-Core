/* PINE OS -- despacho de processos pelo kernel da ROM.
 *
 * Layout (ver Compilador/include/kernel_abi.h):
 *   processo pid no HD   : 0x3400 + pid*256  (13312)
 *   processo pid na iram : 0x0400 + pid*256  (1024)
 *   dados do processo    : 0x2600 + pid*256  (9728)
 *   PCB do processo      : 0x2400 + pid*32   (9216)
 *   saida do kernel      : 0x11FE            (4606), RA inicial do processo
 *
 * Compilar com: pinecc main.c -b 0 -d 2000 -l
 */

void loadProcess(int pid){
    int i; int hdBase; int slotBase;

    hdBase = 13312 + pid * 256;
    slotBase = 1024 + pid * 256;
    i = 0;
    while(i < 256){
        swLoadWord(hdBase, i, slotBase);
        i = i + 1;
    }
}

void initPcb(int pid){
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
    swWriteRam(pcb + 31, 256);              /* tamanho           */
    swWriteRam(pcb, 1);                     /* estado = PRONTO   */
}

int main(void){
    int running; int sel;

    running = 1;
    while(running == 1){
        sel = input();
        if(sel < 10){
            loadProcess(sel);
            initPcb(sel);
            swRunProcess(sel);
        }
        if(sel == 11){
            running = 0;
        }
    }
}
