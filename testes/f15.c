/* Processo longo sem entrada: fib(15) = 610 (~10 s sozinho a 10 kHz). */
int fib(int n){ if (n <= 1) { return n; } return fib(n - 1) + fib(n - 2); }
void main(void){ output(fib(15)); }
