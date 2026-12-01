/* Processo medio sem entrada: fib(12) = 144. */
int fib(int n){ if (n <= 1) { return n; } return fib(n - 1) + fib(n - 2); }
void main(void){ output(fib(12)); }
