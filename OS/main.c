int states[2];
int processAddress[2];
int processLength[2];


int systemLoadProgram(int baseAddress, int size){
    int wordIndex;
    int programSpaceBaseAddress;

    wordIndex = 0;
    programSpaceBaseAddress = 1024;
    while(wordIndex < size){
        swLoadWord(baseAddress, wordIndex, programSpaceBaseAddress);
        wordIndex = wordIndex + 1;
    }

    return 1;

}

int main(void){

    int executing; int programSelect;

    executing = 1;
    processAddress[0] = 13312;    
    processAddress[1] = 14336;  
    processLength[0]  = 1024;    
    processLength[1]  = 1024;

    while(executing == 1){

        programSelect = input();

        if(programSelect == 1){
            systemLoadProgram(processAddress[0], processLength[0]);
            swJump(1024);        
        }
        if(programSelect == 2){
            systemLoadProgram(processAddress[1], processLength[1]);
            swJump(1024);
        }
        if(programSelect == 11){
            executing = 0;
        }
        else{
            executing = 1;
        }

    }

    
}