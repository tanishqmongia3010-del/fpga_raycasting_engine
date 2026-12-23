`timescale 1ns / 1ps
// 2 cycle latency  important
module recip_unit(
input wire clk,
input wire reset ,
input wire start,
input wire [17:0] x_in,
output reg valid ,
output reg [17:0] y_out
    );

localparam [17:0] OUT_MAX = 18'h3FFFF;

// lookup table loaded in bram
(* ram_style = "block" *) reg [15:0] recip_lut [0:1023];
initial begin
$readmemh("recip_lut.mem",recip_lut);
end

reg [4:0] k_comb;// the first 1 bit could take max value 17 so 5 bit
integer i;
always @ (*)
begin
k_comb=0;
for (i=0 ; i <18; i=i+1)
begin
if (x_in[i])
k_comb= i[4:0];
end
end
wire [9:0] idx_comb = (k_comb>=5'd10) ? (x_in >>(k_comb-5'd10)) : (x_in << (5'd10-k_comb));
// make it 10 bits by anyway two cases both we have handled above
reg v_d1;
reg zero_d1;
reg [4:0] k_d1;
reg [15:0] lut_val;

always @ (posedge clk)
begin
if(reset)
begin
v_d1<=1'b0;
zero_d1<=1'b0;
k_d1<=5'b0;
end else begin
v_d1<=start;
zero_d1<=(x_in==18'd0);
k_d1 <= k_comb;
lut_val <= recip_lut[idx_comb];
          end
end
reg [27:0] shifted_left;
reg [4:0]  rshift;
reg [16:0] shifted_right;
reg [17:0] res_comb;
always @ (*) begin
shifted_left =28'd0;
rshift=5'd0;
shifted_right=17'd0;
if (zero_d1) begin
 res_comb = OUT_MAX;
end else if (k_d1 <= 5'd11) begin
shifted_left = {12'd0, lut_val} << (5'd11 - k_d1);
res_comb     = (shifted_left > 28'h3FFFF) ? OUT_MAX : shifted_left[17:0];
end else begin
 rshift = k_d1 - 5'd11;
shifted_right = ({1'b0, lut_val} + (17'd1 << (rshift - 5'd1))) >> rshift;
res_comb = {1'b0, shifted_right};
 end
 end
 always @(posedge clk) begin
if (reset) begin
valid <= 1'b0;
y_out <= 18'd0;
end else begin // if we only keep one cycle lartency than issue ho jayega like ab
// aap kese karoge saara kaam slack timing issues aa jayenge which will create issue
valid <= v_d1;
if (v_d1)
y_out <= res_comb;
 end
 end
endmodule
