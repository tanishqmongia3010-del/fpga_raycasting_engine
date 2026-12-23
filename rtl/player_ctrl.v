`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:
// Engineer:
//
// Create Date: 11.12.2026 06:03:11
// Design Name:
// Module Name: player_ctrl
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
`timescale 1ns / 1ps

module player_ctrl(
    input  wire               clk,
    input  wire               rst,
    input  wire               tick,
    input  wire               btn_up,
    input  wire               btn_down,
    input  wire               btn_left,
    input  wire               btn_right,
    output reg         [15:0] pos_x,
    output reg         [15:0] pos_y,
    output reg  signed [15:0] dir_x,
    output reg  signed [15:0] dir_y,
    output reg  signed [15:0] plane_x,
    output reg  signed [15:0] plane_y
);

    reg signed [15:0] dir_x_lut   [0:255];
    reg signed [15:0] dir_y_lut   [0:255];
    reg signed [15:0] plane_x_lut [0:255];
    reg signed [15:0] plane_y_lut [0:255];
    reg        [7:0]  maze        [0:255];

    initial begin
        $readmemh("dir_x_lut.mem",   dir_x_lut);
        $readmemh("dir_y_lut.mem",   dir_y_lut);
        $readmemh("plane_x_lut.mem", plane_x_lut);
        $readmemh("plane_y_lut.mem", plane_y_lut);
        $readmemh("maze.mem",        maze);
    end

    reg [1:0] up_sync, down_sync, left_sync, right_sync;
    always @(posedge clk) begin
        if (rst) begin
            up_sync    <= 2'b00;
            down_sync  <= 2'b00;
            left_sync  <= 2'b00;
            right_sync <= 2'b00;
        end else begin
            up_sync    <= {up_sync[0],    btn_up};
            down_sync  <= {down_sync[0],  btn_down};
            left_sync  <= {left_sync[0],  btn_left};
            right_sync <= {right_sync[0], btn_right};
        end
    end

    wire up_s    = up_sync[1];
    wire down_s  = down_sync[1];
    wire left_s  = left_sync[1];
    wire right_s = right_sync[1];

    reg [7:0] angle;

    wire signed [15:0] step_x = dir_x >>> 7;
    wire signed [15:0] step_y = dir_y >>> 7;

    wire [15:0] cand_x = (up_s && !down_s) ? (pos_x + step_x) :
                         (down_s && !up_s) ? (pos_x - step_x) : pos_x;
    wire [15:0] cand_y = (up_s && !down_s) ? (pos_y + step_y) :
                         (down_s && !up_s) ? (pos_y - step_y) : pos_y;

    wire x_free = (maze[{pos_y[15:12], cand_x[15:12]}] == 8'd0);
    wire y_free = (maze[{cand_y[15:12], pos_x[15:12]}] == 8'd0);

    always @(posedge clk) begin
        if (rst) begin
            pos_x   <= 16'h2800;
            pos_y   <= 16'h2800;
            angle   <= 8'd0;
            dir_x   <= 16'sd16384;
            dir_y   <= 16'sd0;
            plane_x <= 16'sd0;
            plane_y <= 16'sd10813;
        end else begin
            if (tick) begin
                if (left_s && !right_s)
                    angle <= angle - 8'd2;
                else if (right_s && !left_s)
                    angle <= angle + 8'd2;

                if (x_free)
                    pos_x <= cand_x;
                if (y_free)
                    pos_y <= cand_y;
            end

            dir_x   <= dir_x_lut[angle];
            dir_y   <= dir_y_lut[angle];
            plane_x <= plane_x_lut[angle];
            plane_y <= plane_y_lut[angle];
        end
    end

endmodule
