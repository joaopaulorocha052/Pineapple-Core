
`include "constants.vh"
module pc (end_jump, i_jump, tipo, destino_instrucao, clock, reset, jal_current_inst
);
 
 
input  [4:0] i_jump, tipo;
input [`INST_ADDR_WIDTH-1:0] end_jump;
output reg [`INST_ADDR_WIDTH-1:0] destino_instrucao; 
 
// jal_current_inst e nativamente 32 bits. A zero-extensao agora depende
// de INST_ADDR_WIDTH (antes era fixa em 23 bits, so valia para PC de 9/10 bits).
output [31:0] jal_current_inst;
input clock, reset;
 
assign jal_current_inst = {{(32-`INST_ADDR_WIDTH){1'b0}}, destino_instrucao} + 32'd1;
 
always @ (posedge clock or posedge reset) begin
      if (reset) begin
 
        destino_instrucao <= `BIOS_BASE_ADDRESS;
 
      end else begin
 
        case (tipo)
          5'b00000: destino_instrucao <= destino_instrucao + 1'b1; //Tipo R
          5'b01010: destino_instrucao <= destino_instrucao + 1'b1; //ADDI
          5'b01011: destino_instrucao <= destino_instrucao + 1'b1; //SUBI
          5'b00110: destino_instrucao <= destino_instrucao + 1'b1; //Store
          5'b00101: destino_instrucao <= destino_instrucao + 1'b1; //LW
          5'b00001: destino_instrucao <= end_jump; //JUMP comum e JR (wjump_val ja escolhe entre imediato e ula_1)
          5'b00011: destino_instrucao <= end_jump; //BEQ caso seja igual
          5'b00100: destino_instrucao <= end_jump; //JAL
          5'b11111: destino_instrucao <= destino_instrucao; //halt / espera de input
          5'b11110: destino_instrucao <= `IRQ_VECTOR_ADDRESS; // interrupcao: vai ao vetor
          default:  destino_instrucao <= destino_instrucao + 1'b1;
        endcase  
          
      end
 
    end
endmodule
  