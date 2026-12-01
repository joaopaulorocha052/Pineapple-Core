/* BIOS de diagnostico: testa cada etapa do boot e mostra no LCD.
 * Cada output para a CPU ate o ENTER (SW2).
 *
 *   T1: CPU le o HD (porto A)      -> OUT SO : 4670276  (header 'GCD' do slot 1)
 *   T2: CPU le o SO no HD          -> OUT SO :    8192  (16 bits baixos da 1a palavra do SO)
 *   T3: escreve e executa na iram  -> OUT SO :      77  (ADDI R1,R0,77 gravado em iram[0])
 *
 * Constantes acima de 16 bits sao montadas com 256*256 porque o imediato
 * do ADDI tem 16 bits.
 */
void main(void){
    int w;

    output(swReadRam(13568));                 /* T1: HD 0x3500 */

    w = swReadRam(12288);                     /* T2: HD 0x3000 */
    output(w - (w / (256 * 256)) * (256 * 256));

    swWriteRam(0, 10241 * 256 * 256 + 77);    /* iram[0] = ADDI R1, R0, 77 */
    swWriteRam(1, 1024 * 256 * 256 + 1);      /* iram[1] = JUMP 1 (laco)   */
    swJump(0);                                /* T3 */
}
