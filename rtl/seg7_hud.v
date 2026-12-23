`timescale 1ns / 1ps

module seg7_hud(
    input  wire        clk,
    input  wire        rst,
    input  wire [13:0] score,
    input  wire  [6:0] health,
    input  wire  [6:0] ammo,
    output reg   [6:0] seg,
    output reg   [7:0] an
);

    // Refresh counter (~1.5 kHz per digit)
    reg [19:0] cnt;
    always @(posedge clk) begin
        if (rst) cnt <= 20'd0;
        else     cnt <= cnt + 20'd1;
    end
    wire [2:0] dig_sel = cnt[19:17];

    // Binary to decimal digits
    wire [3:0] s3 = (score / 1000) % 10;
    wire [3:0] s2 = (score / 100)  % 10;
    wire [3:0] s1 = (score / 10)   % 10;
    wire [3:0] s0 =  score         % 10;

    wire [3:0] h1 = (health / 10)  % 10;
    wire [3:0] h0 =  health        % 10;

    wire [3:0] a1 = (ammo / 10)    % 10;
    wire [3:0] a0 =  ammo          % 10;

    reg [3:0] cur_dig;
    always @(*) begin
        an = 8'hFF;
        an[dig_sel] = 1'b0;
        case (dig_sel)
            3'd7: cur_dig = s3;
            3'd6: cur_dig = s2;
            3'd5: cur_dig = s1;
            3'd4: cur_dig = s0;
            3'd3: cur_dig = h1;
            3'd2: cur_dig = h0;
            3'd1: cur_dig = a1;
            3'd0: cur_dig = a0;
        endcase
    end

    // Active-low 7-segment decoder (gfedcba)
    always @(*) begin
        case (cur_dig)
            4'd0: seg = 7'b1000000;
            4'd1: seg = 7'b1111001;
            4'd2: seg = 7'b0100100;
            4'd3: seg = 7'b0110000;
            4'd4: seg = 7'b0011001;
            4'd5: seg = 7'b0010010;
            4'd6: seg = 7'b0000010;
            4'd7: seg = 7'b1111000;
            4'd8: seg = 7'b0000000;
            4'd9: seg = 7'b0010000;
            default: seg = 7'b1111111;
        endcase
    end

endmodule