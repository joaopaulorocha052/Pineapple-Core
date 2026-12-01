// Driver de texto para o LCD 16x2 (HD44780) da DE2-115.
//
// Recebe as duas linhas prontas (16 caracteres ASCII cada, caractere 0 nos
// bits mais significativos) e as escreve no LCD. Depois da inicializacao so
// reescreve quando o texto muda, posicionando o cursor (0x80 / 0xC0) em vez
// de usar Clear Display, para a tela nao piscar. O texto e copiado para
// shown1/shown2 no inicio de cada escrita, entao uma mudanca no meio dela
// so aparece na escrita seguinte.

module LCD_CONTROLLER #(
    parameter CLK_FREQ = 50_000_000 // Clock de 50 MHz da DE2-115
)(
    input  wire         clk,
    input  wire         reset,
    input  wire [127:0] line1,
    input  wire [127:0] line2,
    output reg          en,
    output reg  [9:0]   lcd_instruction_bus   // {RS, RW, DADO[7:0]}
);

    reg [127:0] shown1, shown2;
    reg [5:0]   step;
    reg [2:0]   state;
    reg [19:0]  timer;
    reg [9:0]   current_cmd;

    // Constantes de tempo baseadas em clock de 50MHz (20ns por ciclo)
    localparam T_20MS   = CLK_FREQ / 50;       // estabilizacao inicial
    localparam T_2MS    = CLK_FREQ / 500;      // Clear Display (so na inicializacao)
    localparam T_50US   = CLK_FREQ / 20_000;   // comando/dado padrao
    localparam T_PULSE  = 25;                  // ~500 ns de Enable

    localparam FSM_POWER_ON = 3'd0,
               FSM_SET_DATA = 3'd1,
               FSM_PULSE_HI = 3'd2,
               FSM_WAIT_CMD = 3'd3,
               FSM_IDLE     = 3'd4;

    // Passos: 0-3 inicializacao, 4 cursor na linha 1, 5-20 linha 1,
    //         21 cursor na linha 2, 22-37 linha 2.
    localparam STEP_CLEAR = 6'd2,
               STEP_HOME  = 6'd4,
               STEP_LAST  = 6'd37;

    wire [5:0] idx1 = step - 6'd5;
    wire [5:0] idx2 = step - 6'd22;

    always @(*) begin
        if (step == 6'd0)       current_cmd = {2'b00, 8'h38};  // 8 bits, 2 linhas
        else if (step == 6'd1)  current_cmd = {2'b00, 8'h0C};  // display on, sem cursor
        else if (step == 6'd2)  current_cmd = {2'b00, 8'h01};  // clear
        else if (step == 6'd3)  current_cmd = {2'b00, 8'h06};  // cursor avanca
        else if (step == 6'd4)  current_cmd = {2'b00, 8'h80};  // linha 1, coluna 0
        else if (step <= 6'd20) current_cmd = {2'b10, shown1[127 - 8*idx1 -: 8]};
        else if (step == 6'd21) current_cmd = {2'b00, 8'hC0};  // linha 2, coluna 0
        else                    current_cmd = {2'b10, shown2[127 - 8*idx2 -: 8]};
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state               <= FSM_POWER_ON;
            step                <= 6'd0;
            timer               <= 20'd0;
            en                  <= 1'b0;
            lcd_instruction_bus <= 10'b0;
            shown1              <= {16{" "}};
            shown2              <= {16{" "}};
        end else begin
            case (state)
                FSM_POWER_ON: begin
                    en <= 1'b0;
                    if (timer < T_20MS) begin
                        timer <= timer + 1'b1;
                    end else begin
                        timer  <= 20'd0;
                        step   <= 6'd0;
                        shown1 <= line1;
                        shown2 <= line2;
                        state  <= FSM_SET_DATA;
                    end
                end

                FSM_SET_DATA: begin
                    lcd_instruction_bus <= current_cmd;
                    en                  <= 1'b0;
                    timer               <= 20'd0;
                    state               <= FSM_PULSE_HI;
                end

                FSM_PULSE_HI: begin
                    en <= 1'b1;
                    if (timer < T_PULSE) begin
                        timer <= timer + 1'b1;
                    end else begin
                        en    <= 1'b0;
                        timer <= 20'd0;
                        state <= FSM_WAIT_CMD;
                    end
                end

                FSM_WAIT_CMD: begin
                    en <= 1'b0;
                    if ((step == STEP_CLEAR && timer < T_2MS) ||
                        (step != STEP_CLEAR && timer < T_50US)) begin
                        timer <= timer + 1'b1;
                    end else begin
                        timer <= 20'd0;
                        if (step < STEP_LAST) begin
                            step  <= step + 1'b1;
                            state <= FSM_SET_DATA;
                        end else begin
                            state <= FSM_IDLE;
                        end
                    end
                end

                // Repouso: reescreve so quando o texto muda
                FSM_IDLE: begin
                    en <= 1'b0;
                    if (line1 != shown1 || line2 != shown2) begin
                        shown1 <= line1;
                        shown2 <= line2;
                        step   <= STEP_HOME;
                        state  <= FSM_SET_DATA;
                    end
                end

                default: state <= FSM_POWER_ON;
            endcase
        end
    end

endmodule
