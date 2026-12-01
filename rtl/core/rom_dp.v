// ROM com dois portos de leitura (mesmo clock), inicializada por arquivo MIF.
//
// Usada no HD: o porto A atende o LW da CPU e o porto B o status_display,
// que le o nome dos processos no header de cada slot. No Cyclone IV uma ROM
// dual-port ocupa os mesmos blocos M9K que a de porto unico.

module rom_dp
#(parameter DATA_WIDTH=32, parameter ADDR_WIDTH=8, parameter MIF_FILE_PATH = "HD.mif")
(
	input                         clk,
	input      [(ADDR_WIDTH-1):0] addr_a,
	input      [(ADDR_WIDTH-1):0] addr_b,
	output reg [(DATA_WIDTH-1):0] q_a,
	output reg [(DATA_WIDTH-1):0] q_b
);

	(* ram_init_file = MIF_FILE_PATH *) reg [DATA_WIDTH-1:0] rom[2**ADDR_WIDTH-1:0];

	always @ (posedge clk) begin
		q_a <= rom[addr_a];
		q_b <= rom[addr_b];
	end

endmodule
