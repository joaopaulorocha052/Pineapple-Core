/* Processo curto sem entrada: soma de i*i para i = 0..49 = 40425. */
int vet[50];
void main(void){
    int i; int s;
    i = 0;
    while (i < 50) { vet[i] = i * i; i = i + 1; }
    s = 0; i = 0;
    while (i < 50) { s = s + vet[i]; i = i + 1; }
    output(s);
}
