`timescale 1ns / 1ps

module raycaster_top(
    input  wire       clk,
    input  wire       cpu_resetn, // Active-low Nexys A7 CPU_RESETN
    input  wire       btn_up,
    input  wire       btn_down,
    input  wire       btn_left,
    input  wire       btn_right,
    input  wire       btn_fire,   // BTNC
    output reg        vga_hsync,
    output reg        vga_vsync,
    output reg  [3:0] vga_r,
    output reg  [3:0] vga_g,
    output reg  [3:0] vga_b,
    output wire [6:0] seg,
    output wire [7:0] an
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

    // Capture center column wall height for hitscan depth test
    reg [8:0] center_wall_h;
    always @(posedge clk) begin
        if (rst) center_wall_h <= 9'd0;
        else if (col_we && col_wr_addr == 10'd320)
            center_wall_h <= col_wr_data[8:0];
    end

    // Enemy sprite + shooting + game state
    wire               spr_visible, muzzle_flash;
    wire signed [11:0] spr_sx;
    wire         [8:0] spr_h;
    wire        [13:0] score;
    wire         [6:0] health, ammo;


    // Sprite controller
    wire spr_hit_flash, gun_recoil;
    sprite_unit u_sprite (
        .clk           (clk),
        .rst           (rst),
        .tick          (vblank_start),
        .btn_fire      (btn_fire),
        .pos_x         (pos_x),
        .pos_y         (pos_y),
        .dir_x         (dir_x),
        .dir_y         (dir_y),
        .center_wall_h (center_wall_h),
        .spr_visible   (spr_visible),
        .spr_sx        (spr_sx),
        .spr_h         (spr_h),
        .spr_hit_flash (spr_hit_flash),
        .muzzle_flash  (muzzle_flash),
        .gun_recoil    (gun_recoil),
        .score         (score),
        .health        (health),
        .ammo          (ammo),
        .enemy_x       (),
        .enemy_y       ()
    );

    // 7-segment HUD
    seg7_hud u_hud (
        .clk    (clk),
        .rst    (rst),
        .score  (score),
        .health (health),
        .ammo   (ammo),
        .seg    (seg),
        .an     (an)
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

    // Sprite & Gun ROMs (small enough for distributed/BRAM)
    reg [11:0] enemy_rom [0:255];
    reg [11:0] gun_rom   [0:1023];
    initial begin
        $readmemh("enemy_sprite.mem", enemy_rom);
        $readmemh("gun_sprite.mem",   gun_rom);
    end

    // 1-cycle pipeline delay to match col_buf read
    reg [9:0] sx_d1, sy_d1;
    reg       hsync_d1, vsync_d1, de_d1;
    always @(posedge clk) begin
        if (pix_en) begin
            sx_d1    <= sx;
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

    // Enemy sprite bounds & UV
    wire signed [11:0] spr_half = {3'b000, spr_h[8:1]};
    wire signed [11:0] spr_left = spr_sx - spr_half;
    wire signed [11:0] spr_top  = 12'sd240 - spr_half;
    wire signed [11:0] rel_x    = $signed({2'b00, sx_d1}) - spr_left;
    wire signed [11:0] rel_y    = $signed({2'b00, sy_d1}) - spr_top;

    wire in_spr_box = spr_visible && (spr_h >= wall_h) &&
                      (rel_x >= 12'sd0) && (rel_x < $signed({3'b000, spr_h})) &&
                      (rel_y >= 12'sd0) && (rel_y < $signed({3'b000, spr_h}));

    wire [3:0] spr_u = (rel_x * 16) / (spr_h == 9'd0 ? 9'd1 : spr_h);
    wire [3:0] spr_v = (rel_y * 16) / (spr_h == 9'd0 ? 9'd1 : spr_h);
    wire [11:0] spr_px = enemy_rom[{spr_v, spr_u}];

    // Gun overlay: 128x128 box at bottom-center (x: 256..383, y: 352..479), 4x scale
    wire in_gun = (sx_d1 >= 10'd256) && (sx_d1 < 10'd384) && (sy_d1 >= 10'd352);
    wire [4:0] gun_u = (sx_d1 - 10'd256) >> 2;
    wire [4:0] gun_v = (sy_d1 - 10'd352) >> 2;
    wire [11:0] gun_px = gun_rom[{gun_v, gun_u}];

    // Muzzle flash box above barrel
    wire in_flash = muzzle_flash &&
                    (sx_d1 >= 10'd304) && (sx_d1 < 10'd336) &&
                    (sy_d1 >= 10'd320) && (sy_d1 < 10'd356);

    // Crosshair at screen center (320, 240)
    wire in_crosshair = ((sx_d1 == 10'd320) && (sy_d1 >= 10'd234) && (sy_d1 <= 10'd246)) ||
                        ((sy_d1 == 10'd240) && (sx_d1 >= 10'd314) && (sx_d1 <= 10'd326));

    // Final pixel priority: Crosshair > Gun > Flash > Enemy > Wall/Ceiling/Floor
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

        if (in_spr_box && spr_px != 12'hF0F) begin
            paint_r = spr_px[11:8];
            paint_g = spr_px[7:4];
            paint_b = spr_px[3:0];
        end

        if (in_flash) begin
            paint_r = 4'hF; paint_g = 4'hD; paint_b = 4'h2;
        end

        if (in_gun && gun_px != 12'hF0F) begin
            paint_r = gun_px[11:8];
            paint_g = gun_px[7:4];
            paint_b = gun_px[3:0];
        end

        if (in_crosshair) begin
            paint_r = 4'h0; paint_g = 4'hF; paint_b = 4'h0;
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