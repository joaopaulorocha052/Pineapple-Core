// Status do sistema para o LCD e o painel de LEDs, derivado so do hardware.
//
// pid em execucao  : PC[11:8] - 4, com o PC em 0x400-0xFFF (regiao dos processos)
// esperando input  : halt_flag & R3[1]
// esperando ENTER  : halt_flag & ~R3[1] (apos um output)
// dono da saida    : pid travado no output_strobe (escrita em R1)
// nome do processo : palavra 0 do slot no HD (0x400 + pid*0x100), lida pelo
//                    porto B da ROM do HD; 3 caracteres ASCII em [23:0]
//
// Tela (16x2):
//   linha 1: "P3 FIB  EXEC    " | "P3 FIB  INPUT   " | "P3 FIB  SAIDA   "
//            "SO      MENU    " | "SO      EXEC    "
//   linha 2: "OUT FIB:     610"  (dono da ultima saida + valor, ate 8 digitos)

module status_display (
    input              clk,            // CLOCK_50 (mesmo clock da ROM do HD)
    input              reset,
    input      [12:0]  pc,
    input              halt_flag,
    input              input_cfg,      // R3[1]
    input              output_strobe,
    input      [31:0]  output_value,   // R1
    input      [31:0]  hd_q,           // porto B da ROM do HD
    output     [12:0]  hd_addr,
    output reg [127:0] line1,
    output reg [127:0] line2,
    output     [0:9]   proc_leds       // LED i aceso com o processo i executando
);

    wire       in_proc = ~pc[12] & (pc[11] | pc[10]);
    wire       in_os   = ~pc[12] & ~pc[11] & ~pc[10];
    wire [3:0] pid_now = pc[11:8] - 4'd4;

    wire wait_input  = halt_flag &  input_cfg;
    wire wait_output = halt_flag & ~input_cfg;

    /*********************** estado travado ***********************/
    reg [3:0] last_pid;  reg last_valid;     // ultimo processo que executou
    reg [3:0] out_pid;   reg out_is_proc;  reg out_valid;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            last_pid <= 4'd0; last_valid <= 1'b0;
            out_pid  <= 4'd0; out_is_proc <= 1'b0; out_valid <= 1'b0;
        end else begin
            if (in_proc) begin
                last_pid   <= pid_now;
                last_valid <= 1'b1;
            end else if (wait_input & in_os) begin
                last_valid <= 1'b0;          // de volta ao menu do SO
            end
            if (output_strobe) begin
                out_pid     <= pid_now;
                out_is_proc <= in_proc;
                out_valid   <= 1'b1;
            end
        end
    end

    /*********************** nomes pelo porto B do HD ***********************/
    // Dois nomes por tela: o da linha 1 e o do dono da saida. O porto B
    // alterna entre os dois slots a cada ciclo (latencia de 1 ciclo da ROM).
    wire [3:0] pid_line1 = wait_output ? out_pid : (in_proc ? pid_now : last_pid);
    reg        sel = 1'b0;
    reg [23:0] name1, name2;

    assign hd_addr = {1'b0, (sel ? out_pid : pid_line1) + 4'd4, 8'd0};

    always @(posedge clk) begin
        sel <= ~sel;
        if (sel) name1 <= hd_q[23:0];        // q pedido no ciclo anterior (sel=0)
        else     name2 <= hd_q[23:0];
    end

    /*********************** formatacao ***********************/
    function [7:0] printable(input [7:0] c);
        printable = (c >= 8'h20 && c < 8'h7F) ? c : " ";
    endfunction

    function [23:0] name_txt(input [23:0] n);
        name_txt = {printable(n[23:16]), printable(n[15:8]), printable(n[7:0])};
    endfunction

    wire [41:0] out_bcd;
    Binary_to_BCD out_bcd_conv (.bin(output_value), .bcd(out_bcd));

    // 8 digitos sem zeros a esquerda
    reg [63:0] num_txt;
    reg        leading;
    integer    k;
    always @(*) begin
        leading = 1'b1;
        for (k = 7; k >= 0; k = k - 1) begin
            if (leading && out_bcd[4*k +: 4] == 4'd0 && k != 0)
                num_txt[8*k +: 8] = " ";
            else begin
                leading = 1'b0;
                num_txt[8*k +: 8] = {4'h3, out_bcd[4*k +: 4]};
            end
        end
    end

    wire [63:0] proc_prefix = {"P", 4'h3, pid_line1, " ", name_txt(name1), "  "};

    always @(*) begin
        if (wait_input & in_os)
            line1 = {"SO      ", "MENU    "};
        else if (wait_input & in_proc)
            line1 = {proc_prefix, "INPUT   "};
        else if (wait_output)
            line1 = out_is_proc ? {proc_prefix, "SAIDA   "} : {"SO      ", "SAIDA   "};
        else if (in_proc | last_valid)
            line1 = {proc_prefix, "EXEC    "};
        else
            line1 = {"SO      ", "EXEC    "};

        if (!out_valid)
            line2 = {"OUT:", "            "};
        else if (out_is_proc)
            line2 = {"OUT ", name_txt(name2), ":", num_txt};
        else
            line2 = {"OUT SO :", num_txt};
    end

    /*********************** painel de processos ***********************/
    genvar i;
    generate
        for (i = 0; i < 10; i = i + 1) begin : leds
            assign proc_leds[i] = in_proc & (pid_now == i);
        end
    endgenerate

endmodule
