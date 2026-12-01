`include "constants.vh"

module Processador (CLOCK_50, _mem_clock,teste, reset, halt_flag, reset_config_flag, input_value, output_value, config_value, teste_end, teste, input_debug, teste_apocal, sp_test, fp_test, output_strobe, hd_addr_b, hd_data_b);

/*********************** MAPA DE MEMORIA ***********************
 * Fetch (PC, 13 bits, ver constants.vh):
 *   0x0000 - 0x0FFF : memoria de instrucao (iram, 4096 palavras)
 *   0x1000 - 0x1FFF : BIOS ROM (bit 12 do PC = 1)
 *                     vetor de interrupcao = IRQ_VECTOR_ADDRESS
 *
 * Load/Store (endereco calculado pela ULA):
 *   0x0000 - 0x0FFF : escrita na iram
 *   0x1000 - 0x1FFF : reservado (escrita ignorada)
 *   0x2000 - 0x2FFF : RAM de dados (4096 palavras, indice = addr - 0x2000)
 *   0x3000 - 0x4FFF : HD (8192 palavras, somente leitura, indice = addr - 0x3000)
 *
 * O compilador deve usar -d 2000 (hex) ou outro valor em 0x2000..0x2FFF
 * como endereco base de dados. Todos os enderecos cabem no imediato de
 * 16 bits com sinal (max 0x7FFF).
 ***************************************************************/
localparam [31:0] IRAM_END  = 32'h0000_1000; // primeiro endereco apos a iram
localparam [31:0] DRAM_BASE = 32'h0000_2000;
localparam [31:0] DRAM_END  = 32'h0000_3000; // primeiro endereco apos a dram
localparam [31:0] HDD_BASE  = 32'h0000_3000;
localparam [31:0] HDD_END   = 32'h0000_5000; // primeiro endereco apos o HD

localparam IRAM_ADDR_WIDTH = `INST_ADDR_WIDTH - 1; // 12 -> 4096 palavras
localparam DRAM_ADDR_WIDTH = 12;                   // 4096 palavras
localparam HDD_ADDR_WIDTH  = 13;                   // 8192 palavras


wire [31:0] _mem_output;
input _mem_clock;
wire clk, div_clock;
wire [`INST_ADDR_WIDTH-1:0] end_instrucao;
wire [31:0] wjal_current_inst;
wire [31:0] instrucao, ULA_result, ula_1, ula_2, wim, wim_ex, wula_im;
wire [4:0] type, wselect, wdest, wsrc1, wsrc2, wshift, wi_jump, wsign_extend, wtype;
wire [`INST_ADDR_WIDTH-1:0] wend_jump;
input CLOCK_50, reset, halt_flag, reset_config_flag;
input [31:0] input_value;
output [31:0] output_value, config_value, teste, input_debug, teste_apocal, sp_test, fp_test;
wire wreg_write, wram_write, _mem_to_reg, wis_jal;
output [`INST_ADDR_WIDTH-1:0] teste_end;
output output_strobe;

// Porto B (somente leitura) da ROM do HD, usado pelo status_display para ler
// o nome dos processos no header dos slots. Indice local do HD (0..8191).
input  [12:0] hd_addr_b;
output [31:0] hd_data_b;


wire wreg_write_ctl, wram_write_ctl, irq_take;
wire [4:0] _inst_type_h;


assign output_strobe = wreg_write && (wdest == 1);

wire [IRAM_ADDR_WIDTH-1:0] fetch_local_addr;
wire [31:0] bios_instruction, iram_instruction;

addr_decoder fetch_instr_decoder(.instr_address(end_instrucao),
                                .bios_instr(bios_instruction),
                                .iram_instr(iram_instruction),
                                .local_addr(fetch_local_addr),
                                .fetch_instr(instrucao)
                                );

unidade_de_controle control(.instrucao(instrucao), 
                            .reg_write(wreg_write_ctl), 
                            .select(wselect), 
                            .dest(wdest), 
                            .src1(wsrc1), 
                            .src2(wsrc2), 
                            .shiftAmnt(wshift), 
                            .instr_type(type), 
                            .end_jump(wend_jump), 
                            .i_jump(wi_jump),
                            .sign_extend(wsign_extend),
                            .extended_immediate(wim),
                            .ram_write(wram_write_ctl),
                            .mem_to_reg(_mem_to_reg),
                            .is_jal(wis_jal)
                            );
wire [4:0]wpc_mult_select;
wire wupdated;

assign teste_end = end_instrucao;

assign wpc_mult_select = (type == 5'b00011) ? (ULA_result == 1) ? type : 5'b0 : type;
assign wupdated = wpc_mult_select ? 1'b0 : 1'b1;


wire [4:0] _inst_type;
multiplexer2 halt_check(.in1(wpc_mult_select),
                        .in2(5'b11111),
                        .select(halt_flag),
                        .out(_inst_type_h)
);

wire wis_jr;
assign wis_jr = (instrucao[31:26] == 5'b00010) ?  1'b1 : 1'b0;

wire [`INST_ADDR_WIDTH-1:0] wjump_val;

multiplexer2 reg_or_im(
                                .in1(wend_jump),
                                .in2(ula_1),
                                .select(wis_jr),
                                .out(wjump_val)
);


assign wreg_write = wreg_write_ctl & ~irq_take;   
assign wram_write = wram_write_ctl & ~irq_take;
assign _inst_type = irq_take ? 5'b11110 : _inst_type_h;

/************************ Timer de preempcao ************************
 * Conta so com o PC na regiao dos processos (iram 0x400-0xFFF). O SO
 * (0x000-0x3FF) e o kernel/BIOS (0x1000+) nao sao preemptiveis, e o
 * contador zera sempre que o PC sai da regiao: cada despacho recebe o
 * quantum inteiro. A espera de E/S (halt_flag) so pausa a contagem.
 *
 * A IRQ fica pendente (timer_flag) enquanto:
 *   - a CPU esta parada (halt_flag), ou
 *   - R3[1] = 1, isto e, dentro de input() entre ADDI R3,2 e ADDI R3,0;
 *     preemptar ai faria o processo exigir dois ENTERs ao voltar.
 ********************************************************************/
localparam TIMER_QUANTUM = 500;   // instrucoes por quantum

wire in_process_region = ~end_instrucao[`INST_ADDR_WIDTH-1] &
                         (end_instrucao[11] | end_instrucao[10]);
wire timer_flag;

timer #(.MAX_COUNT(TIMER_QUANTUM)) u_timer (
    .clk(CLOCK_50), .reset(reset),
    .en(~halt_flag & in_process_region),
    .clear(irq_take | ~in_process_region),
    .timeout_flag(timer_flag)
);

assign irq_take = timer_flag & in_process_region & ~halt_flag & ~config_value[1];


pc pc(.end_jump(wjump_val), 
        .i_jump(5'b0), //jump instr
        .tipo(_inst_type), 
        .destino_instrucao(end_instrucao), 
        .clock(CLOCK_50),
        .reset(reset),
        .jal_current_inst(wjal_current_inst));
           
rom #(.ADDR_WIDTH(`BIOS_ROM_ADDR_WIDTH)) u_bios (.addr(fetch_local_addr[`BIOS_ROM_ADDR_WIDTH-1:0]),
                .clk(~CLOCK_50),
                .q(bios_instruction)
                );

wire [31:0] rom_output, rom_offset, mem_or_rom_data;

assign rom_offset = ULA_result - HDD_BASE;

rom_dp #(.ADDR_WIDTH(HDD_ADDR_WIDTH), .MIF_FILE_PATH("HD.mif")) u_hd (
                                                    .clk(_mem_clock),
                                                    .addr_a(rom_offset[HDD_ADDR_WIDTH-1:0]),
                                                    .q_a(rom_output),
                                                    .addr_b(hd_addr_b),
                                                    .q_b(hd_data_b)
                                                        );

wire rom_load;
assign rom_load = (ULA_result >= HDD_BASE ) && (ULA_result < HDD_END);


/************************ Decodificacao de enables ************************/
wire iram_enable, dram_enable;

assign iram_enable = wram_write && (ULA_result <  IRAM_END);
assign dram_enable = wram_write && (ULA_result >= DRAM_BASE) && (ULA_result < DRAM_END);

/************************ Memoria de instrucao (iram) ************************/
// Dual-port: leitura pelo PC (fetch) e escrita pela ULA (sw).
// A leitura usa ~CLOCK_50, igual a BIOS ROM.
memoria_ram #(.DATA_WIDTH(32), .ADDR_WIDTH(IRAM_ADDR_WIDTH)) iram (
                     .data(ula_2),
                     .read_addr(fetch_local_addr),
                     .write_addr(ULA_result[IRAM_ADDR_WIDTH-1:0]),
                     .we(iram_enable),
                     .read_clock(~CLOCK_50),
                     .write_clock(CLOCK_50),
                     .q(iram_instruction));

wire [2:0] wfinal_select;
assign wfinal_select = wis_jal ? 3'b010 : (_mem_to_reg ? 3'b001 : 3'b000);

wire [31:0] wfinal_value;
assign mem_or_rom_data = rom_load ? rom_output : _mem_output;

multiplexer3 valor_final(
                            .in1(ULA_result),
                            .in2(mem_or_rom_data),
                            .in3(wjal_current_inst),
                            .select(wfinal_select),
                            .out(wfinal_value)
                            );

registradores registradores(.src1(wsrc1), //1
                            .src2(wsrc2), //0
                            .dest(wdest), //0
                            .wrt_data(wfinal_value),
                            .out1(ula_1),
                            .out2(ula_2),
                            .clk(CLOCK_50),
                            .reg_write(wreg_write),
                            .input_value(input_value),
                            .output_value(output_value), 
                            .config_value(config_value),
                            .input_debug(input_debug),
                            .sp(sp_test),
                            .fp(fp_test),
                            .irq_take(irq_take), 
                            .irq_pc({{(32-`INST_ADDR_WIDTH){1'b0}}, end_instrucao})
                            );
                                     

SignExtend SignExtend(.imediato(wim), 
                             .imediato_extendido(wim_ex));

multiplexer2 ula_mult(.in1(ula_2), 
                         .in2(wim_ex), 
                         .select(wsign_extend), 
                         .out(wula_im));

ULA ULA (.op1(ula_1), 
            .op2(wula_im), 
            .select(wselect), 
            .shiftAmnt(wshift), 
            .out(ULA_result));

/************************ Memoria de dados ************************/
// Indice = ULA_result - 0x2000 (4096 palavras).
wire [31:0] dram_offset = ULA_result - DRAM_BASE;

memoria_ram #(.DATA_WIDTH(32), .ADDR_WIDTH(DRAM_ADDR_WIDTH)) ram(
                .data(ula_2),
                .read_addr(dram_offset[DRAM_ADDR_WIDTH-1:0]),
                .write_addr(dram_offset[DRAM_ADDR_WIDTH-1:0]),
                .we(dram_enable),
                .read_clock(_mem_clock),
                .write_clock(CLOCK_50),
                .q(_mem_output)
                );

endmodule