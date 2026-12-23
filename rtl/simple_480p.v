`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:
// Engineer:
//
// Create Date: 24.11.2026 17:22:30
// Design Name:
// Module Name: simple_480p
// Project Name:
// Target Devices:
// Tool Versions:
// Description:
//
// Dependencies:
//
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
//
//////////////////////////////////////////////////////////////////////////////////
module simple_480p(
    input  wire       clk,  // 25.175 MHz (or 25 MHz) pixel clock
    input  wire       rst,  // reset in pixel clock domain
    input wire  pix_en,
    output reg  [9:0] sx,       //  (0..799)
    output reg  [9:0] sy,       // (0..524)
    output wire       hsync,    // horizontal sync (active low)
    output wire       vsync,    // vertical sync (active low)
    output wire       de        // data enable (low in blanking region )
    );
localparam ha_end=639;
localparam hs_sta = ha_end + 16;//655 end of front porch including it agle se start hai front porch
localparam hs_end = hs_sta+ 96;  // 751 end of front sync
localparam line  = 799; // last pixel
localparam va_end=479;
localparam vs_sta=va_end+10;//end of front porch (489)
localparam vs_end=vs_sta+2;
localparam screen=524;// last line of frame
assign hsync = ~(sx >= hs_sta + 1 && sx <= hs_end );
assign vsync = ~(sy >= vs_sta + 1 && sy <= vs_end );
assign de    = (sx <= ha_end && sy <= va_end );// high in visble region
always @ (posedge clk)
begin
if (rst) begin
sx<=10'd0;
sy<=10'd0;
end else if (pix_en) begin
 if (sx==line) begin
sx  <= 10'd0;
sy  <= (sy==screen)? 10'd0:sy+10'd1;
end
else begin
sx<=sx+10'd1;
end
end
end
endmodule
