`timescale 1ns / 1ps

module raycaster_top(
    input  wire       clk,
    input  wire       cpu_resetn, // Active-low Nexys A7 CPU_RESETN
    input  wire       btn_up,
    input  wire       btn_down,
    input  wire       btn_left,
    input  wire       btn_right,
    output reg        vga_hsync,
    output reg        vga_vsync,
    output reg  [3:0] vga_r,
    output reg  [3:0] vga_g,
    output reg  [3:0] vga_b
);

    wire rst = ~cpu_resetn;

    // 25 MHz pixel enable
    reg [1:0] clk_div = 2'd0;
    always @(posedge clk) begin
        if (rst) clk_div <= 2'd0;
        else     clk_div <= clk_div + 2'd1;
    end
    wire pix_en = (clk_div == 2'd3);

    // VGA timing
    wire [9:0] sx, sy;
    wire hsync, vsync, de;
    simple_480p display (
        .clk    (clk),
        .pix_en (pix_en),
        .rst    (rst),
        .sx     (sx),
        .sy     (sy),
        .hsync  (hsync),
        .vsync  (vsync),
        .de     (de)
    );

    // Vblank ping-pong control
    wire vblank_start = pix_en && (sy == 10'd480) && (sx == 10'd0);
    wire engine_done;
    reg  buf_sel     = 1'b0;
    reg  start_frame = 1'b0;
    always @(posedge clk) begin
        if (rst) begin
            buf_sel     <= 1'b0;
            start_frame <= 1'b0;
        end else begin
            start_frame <= 1'b0;
            if (vblank_start && engine_done) begin
                buf_sel     <= ~buf_sel;
                start_frame <= 1'b1;
            end
        end
    end

    // Player controller
    wire        [15:0] pos_x, pos_y;
    wire signed [15:0] dir_x, dir_y, plane_x, plane_y;
    player_ctrl u_player (
        .clk       (clk),
        .rst       (rst),
        .tick      (vblank_start),
        .btn_up    (btn_up),
        .btn_down  (btn_down),
        .btn_left  (btn_left),
        .btn_right (btn_right),
        .pos_x     (pos_x),
        .pos_y     (pos_y),
        .dir_x     (dir_x),
        .dir_y     (dir_y),
        .plane_x   (plane_x),
        .plane_y   (plane_y)
    );

    // Raycaster engine
    wire       col_we;
    wire [9:0] col_wr_addr;
    wire [30:0] engine_col_data;
    // The untextured VGA renderer and reference vectors use side and height only.
    wire [9:0] col_wr_data = {engine_col_data[30], engine_col_data[8:0]};
    raycaster_engine u_engine (
        .clk         (clk),
        .rst         (rst),
        .start_frame (start_frame),
        .pos_x       (pos_x),
        .pos_y       (pos_y),
        .dir_x       (dir_x),
        .dir_y       (dir_y),
        .plane_x     (plane_x),
        .plane_y     (plane_y),
        .done        (engine_done),
        .col_we      (col_we),
        .col_wr_addr (col_wr_addr),
        .col_wr_data (engine_col_data)
    );

    // Dual-port column buffer
    (* ram_style = "block" *) reg [9:0] col_buf [0:2047];
    wire [10:0] wr_addr = {~buf_sel, col_wr_addr};
    wire [10:0] rd_addr = { buf_sel, sx};
    reg  [9:0]  col_rd_data;

    always @(posedge clk) begin
        if (col_we) col_buf[wr_addr] <= col_wr_data;
    end
    always @(posedge clk) begin
        if (pix_en) col_rd_data <= col_buf[rd_addr];
    end

    // 1-cycle pipeline delay to match col_buf read
    reg [9:0] sy_d1;
    reg       hsync_d1, vsync_d1, de_d1;
    always @(posedge clk) begin
        if (pix_en) begin
            sy_d1    <= sy;
            hsync_d1 <= hsync;
            vsync_d1 <= vsync;
            de_d1    <= de;
        end
    end

    // Wall bounds
    wire       wall_side   = col_rd_data[9];
    wire [8:0] wall_h      = col_rd_data[8:0];
    wire [9:0] half_h      = {2'b00, wall_h[8:1]};
    wire [9:0] wall_top    = 10'd240 - half_h;
    wire [9:0] wall_bottom = 10'd240 + half_h;

    // Shade the ceiling, walls and floor.
    reg [3:0] paint_r, paint_g, paint_b;
    always @(*) begin
        if (sy_d1 < wall_top) begin
            paint_r = 4'h1; paint_g = 4'h2; paint_b = 4'h4; // Ceiling
        end else if (sy_d1 < wall_bottom) begin
            if (wall_side == 1'b0) begin
                paint_r = 4'hE; paint_g = 4'h7; paint_b = 4'h2;
            end else begin
                paint_r = 4'h9; paint_g = 4'h4; paint_b = 4'h1;
            end
        end else begin
            paint_r = 4'h2; paint_g = 4'h3; paint_b = 4'h2; // Floor
        end

    end

    // VGA outputs
    always @(posedge clk) begin
        if (pix_en) begin
            vga_hsync <= hsync_d1;
            vga_vsync <= vsync_d1;
            vga_r     <= de_d1 ? paint_r : 4'h0;
            vga_g     <= de_d1 ? paint_g : 4'h0;
            vga_b     <= de_d1 ? paint_b : 4'h0;
        end
    end

endmodule