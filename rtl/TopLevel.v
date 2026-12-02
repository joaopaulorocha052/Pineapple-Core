
module TopLevel (
    input CLOCK_50,
    input [0:10] V_SW,
    input KEY0,              // ENTER: botao KEY0 (ativo em 0, debounce na placa)
    output [0:9] G_LEDR,
    output [0:8] G_LEDG,
    output [6:0] HEX1,
    output [6:0] HEX2,
    output [6:0] HEX3,
    output [6:0] HEX4,
    output [12:0] LCD_BUS
);


    assign G_LEDG[8] = _halt_flag || _output_strobe;
    wire _halt_flag, _reset_config_flag, _clk, _lcd_clock;

    wire [31:0] _input, _config, _output, _teste, _teste_end, _bcd, lixo, _extended_input;
    wire [6:0] _hex1 , _hex2, _hex3, _hex4;

   //wire [31:0] sp_test, fp_test, mem_test, teste_apocal;

     `ifdef DEBUG_MODE
        FrequencyDivider #(.FREQ_HZ(10_000)) fdiv (.in_clk(CLOCK_50), .out_clk(_clk), .en(V_SW[0]));
    `else
        FrequencyDivider #(.FREQ_HZ(10_000)) fdiv (.in_clk(CLOCK_50), .out_clk(_clk), .en(V_SW[0]));
    `endif


    FrequencyDivider #(.FREQ_HZ(500)) LcdClockDriver (.in_clk(CLOCK_50), .out_clk(_lcd_clock), .en(1));

    /************************ Power-on reset ************************
     * Segura o reset por 2^20 ciclos de CLOCK_50 (~21 ms) logo apos a
     * configuracao do FPGA, em OU com a chave de reset (V_SW[1]). Assim o
     * PC sempre comeca na BIOS (0x1000), mesmo que a chave nunca seja
     * acionada ou esteja na posicao invertida.
     ****************************************************************/
    reg  [19:0] por_count = 20'd0;
    wire        por_active = ~&por_count;
    always @(posedge CLOCK_50)
        if (por_active) por_count <= por_count + 20'd1;
    wire _sys_reset = V_SW[1] | por_active;

    /************************ ENTER pelo KEY0 ************************
     * O KEY0 da DE2-115 ja tem debounce (Schmitt trigger) e e ativo em 0:
     * apertado = 0. Dois flip-flops sincronizam o sinal com o CLOCK_50.
     * O IO detecta a borda de subida de _enter, ou seja, o ENTER acontece
     * no momento em que o botao e apertado (um ENTER por toque).
     *******************************************************************/
    reg [1:0] key0_sync = 2'b11;
    always @(posedge CLOCK_50) key0_sync <= {key0_sync[0], KEY0};
    wire _enter = ~key0_sync[1];

    wire _output_strobe;
    IO IoModule (.clk(_clk),
                  .output_value_register(_output),
                  .input_value_register(_input),
                  .io_config(_config),
                  .enter(_enter), 
                  .halt_flag(_halt_flag),
                    /*input and output pins*/
                  .input_value(lixo), 
                  .output_value(output_pins),
                  .reset(_sys_reset),
                  .reset_config_flag(_reset_config_flag),
                  .output_strobe(_output_strobe)
                  );
   SignExtend extends_input_value(.imediato(V_SW[3:9]), .imediato_extendido(_extended_input));



    wire [12:0] _hd_addr_b;
    wire [31:0] _hd_data_b;

    Processador CPU (.CLOCK_50(_clk), 
                     ._mem_clock(CLOCK_50), 
                     .reset(_sys_reset), 
                     .halt_flag(_halt_flag),
                     .input_value({25'b0, V_SW[3:9]}),
                     .config_value(_config),
                     .output_value(_output),
                     .reset_config_flag(_reset_config_flag),
                     .teste_end(_teste_end),
                     .output_strobe(_output_strobe),
                     .hd_addr_b(_hd_addr_b),
                     .hd_data_b(_hd_data_b)
                     );

    /************* Status: LCD (processo/estado/saida) e LEDs vermelhos *************/
    wire [127:0] _lcd_line1, _lcd_line2;
    wire [0:9]   _proc_leds;

    status_display status (.clk(CLOCK_50),
                           .reset(_sys_reset),
                           .pc(_teste_end[12:0]),
                           .halt_flag(_halt_flag),
                           .input_cfg(_config[1]),
                           .output_strobe(_output_strobe),
                           .output_value(_output),
                           .hd_q(_hd_data_b),
                           .hd_addr(_hd_addr_b),
                           .line1(_lcd_line1),
                           .line2(_lcd_line2),
                           .proc_leds(_proc_leds)
                           );

    // LED vermelho i aceso enquanto o processo i executa
    assign G_LEDR = _proc_leds;

    wire[9:0] lcd_instruction;
    wire enable_lcd;
    LCD_CONTROLLER lcd(.clk(CLOCK_50), .reset(V_SW[10]), .line1(_lcd_line1), .line2(_lcd_line2), .en(enable_lcd), .lcd_instruction_bus(lcd_instruction));
    // Mapeamento corrigido baseado na nova pinagem de 14 bits:
    assign LCD_BUS = {
        1'b1,                  // LCD_BUS[12] -> L6 (Luz acesa)
        1'b1,                  // LCD_BUS[11] -> L5 (Alimentação ligada)
        lcd_instruction[9],    // LCD_BUS[10] -> M2 (RS externo mapeado pelo controlador)
        lcd_instruction[8],    // LCD_BUS[9]  -> M1 (RW externo mapeado pelo controlador)
        enable_lcd,            // LCD_BUS[8]  -> L4 (Enable)
        lcd_instruction[7:0]   // LCD_BUS[7:0] -> L3 a M5 (Barramento de 8 bits de Dados)
    };


    // 7 segmentos: valor atual das chaves de entrada (V_SW[3:9], 0..127)
    Binary_to_BCD bin2bcd(.bin({25'b0, V_SW[3:9]}), .bcd(_bcd));
    seven_segments seg1(.in(_bcd[3:0]), .segmentos(_hex1));
    seven_segments seg2(.in(_bcd[7:4]), .segmentos(_hex2));
    seven_segments seg3(.in(_bcd[11:8]), .segmentos(_hex3));
    seven_segments seg4(.in(_bcd[15:12]), .segmentos(_hex4));
    
    assign HEX1 = _hex1;
    assign HEX2 = _hex2;
    assign HEX3 = _hex3;
    assign HEX4 = _hex4;
    
    assign G_LEDG[0:7] = _teste_end;
endmodule
