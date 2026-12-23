`timescale 1ns / 1ps

module sprite_unit(
    input  wire               clk,
    input  wire               rst,
    input  wire               tick,
    input  wire               btn_fire,
    input  wire        [15:0] pos_x,
    input  wire        [15:0] pos_y,
    input  wire signed [15:0] dir_x,
    input  wire signed [15:0] dir_y,
    input  wire         [8:0] center_wall_h,
    output reg                spr_visible,
    output reg  signed [11:0] spr_sx,
    output reg          [8:0] spr_h,
    output reg                spr_hit_flash,
    output reg                muzzle_flash,
    output reg                gun_recoil,
    output reg         [13:0] score,
    output reg          [6:0] health,
    output reg          [6:0] ammo,
    output wire        [15:0] enemy_x,
    output wire        [15:0] enemy_y
);

    reg [7:0] maze [0:255];
    initial $readmemh("maze.mem", maze);

    reg [15:0] e_x, e_y;
    assign enemy_x = e_x;
    assign enemy_y = e_y;
    wire [15:0] speed = (score >= 14'd300) ? 16'd56 : (score >= 14'd200) ? 16'd44 : (score >= 14'd100) ? 16'd38 : 16'd32;
    reg [2:0]  e_hp;
    reg [5:0]  atk_cd;
    reg [3:0]  fire_cd;
    reg [2:0]  hit_cd;
    reg        fire_prev;
    reg [7:0]  lfsr;

    // 2-stage button sync
    reg [1:0] fire_sync;
    always @(posedge clk) begin
        if (rst) fire_sync <= 2'b00;
        else     fire_sync <= {fire_sync[0], btn_fire};
    end
    wire fire_pulse = fire_sync[1] && !fire_prev;

    // World-space delta (Q5.12 signed)
    wire signed [16:0] dx = $signed({1'b0, e_x}) - $signed({1'b0, pos_x});
    wire signed [16:0] dy = $signed({1'b0, e_y}) - $signed({1'b0, pos_y});
    wire [16:0] abs_dx = dx[16] ? -dx : dx;
    wire [16:0] abs_dy = dy[16] ? -dy : dy;
    wire [17:0] manhattan_dist = abs_dx + abs_dy;

    // Camera-space transform: depth = dot(d, dir), lat = dot(d, perp(dir))
    wire signed [32:0] depth_full = (dx * dir_x) + (dy * dir_y);
    wire signed [32:0] lat_full   = (dy * dir_x) - (dx * dir_y);
    wire signed [17:0] depth_q12  = depth_full >>> 14;
    wire signed [17:0] lat_q12    = lat_full   >>> 14;

    // Dedicated reciprocal for 1 / depth (Q4.12 -> Q2.16)
    reg         recip_start;
    reg  [17:0] recip_in;
    wire        recip_valid;
    wire [17:0] recip_out;

    recip_unit u_spr_recip (
        .clk   (clk),
        .reset   (rst),
        .start (recip_start),
        .x_in  (recip_in),
        .valid (recip_valid),
        .y_out (recip_out)
    );

    reg signed [17:0] lat_latched;
    reg               in_front;

    // Fixed-point projection (exact Q2.16 scaling):
    // spr_h  = (480 * recip_out) >> 16
    // sx_off = (lat_q12 * recip_out * 485) >>> 28   [485 = 320 / 0.66]
    wire [27:0] raw_h = (28'd480 * recip_out) >> 16;
    wire signed [35:0] lat_inv = lat_latched * $signed({1'b0, recip_out});
    wire signed [46:0] sx_off  = (lat_inv * 47'sd485) >>> 28;

    // Chase step (~0.5 cells/sec at 60 FPS)
    wire [15:0] next_ex = (pos_x > e_x) ? (e_x + speed) : (e_x - speed);
    wire [15:0] next_ey = (pos_y > e_y) ? (e_y + speed) : (e_y - speed);
    wire ex_free = (maze[{e_y[15:12], next_ex[15:12]}] == 8'd0);
    wire ey_free = (maze[{next_ey[15:12], e_x[15:12]}] == 8'd0);

    // Hitscan: center column (320) inside sprite X span & in front of wall
    wire signed [11:0] half_w = {3'b000, spr_h[8:1]};
    wire hit_center = spr_visible &&
                      (12'sd320 >= (spr_sx - half_w)) &&
                      (12'sd320 <= (spr_sx + half_w)) &&
                      (spr_h >= center_wall_h);

    // 4 open respawn points in the maze
    wire [15:0] spawn_x = (lfsr[1:0] == 2'd0) ? 16'h5800 :
                          (lfsr[1:0] == 2'd1) ? 16'hA800 :
                          (lfsr[1:0] == 2'd2) ? 16'h5800 : 16'hA800;
    wire [15:0] spawn_y = (lfsr[1:0] == 2'd0) ? 16'h5800 :
                          (lfsr[1:0] == 2'd1) ? 16'h5800 :
                          (lfsr[1:0] == 2'd2) ? 16'hA800 : 16'hA800;

    always @(posedge clk) begin
        if (rst) begin
            e_x           <= 16'h3C00; // (3.75, 2.5) - directly in front at spawn
            e_y           <= 16'h2800;
            e_hp          <= 3'd3;
            atk_cd        <= 6'd0;
            fire_cd       <= 4'd0;
            hit_cd        <= 3'd0;
            fire_prev     <= 1'b0;
            lfsr          <= 8'hA5;
            recip_start   <= 1'b0;
            recip_in      <= 18'd0;
            lat_latched   <= 18'sd0;
            in_front      <= 1'b0;
            spr_visible   <= 1'b0;
            spr_sx        <= 12'sd320;
            spr_h         <= 9'd0;
            spr_hit_flash <= 1'b0;
            muzzle_flash  <= 1'b0;
            gun_recoil    <= 1'b0;
            score         <= 14'd0;
            health        <= 7'd100;
            ammo          <= 7'd50;
        end else begin
            recip_start <= 1'b0;
            lfsr        <= {lfsr[6:0], lfsr[7] ^ lfsr[5] ^ lfsr[4] ^ lfsr[3]};

            if (tick) begin
                fire_prev <= fire_sync[1];

                if (fire_cd != 4'd0) fire_cd <= fire_cd - 4'd1;
                if (hit_cd  != 3'd0) hit_cd  <= hit_cd  - 3'd1;
                if (atk_cd  != 6'd0) atk_cd  <= atk_cd  - 6'd1;

                muzzle_flash  <= (fire_cd > 4'd7);
                gun_recoil    <= (fire_cd > 4'd4);
                spr_hit_flash <= (hit_cd  != 3'd0);

                // Project enemy if in front of camera (> 0.25 cells)
                if (depth_q12 > 18'sd1024) begin
                    in_front    <= 1'b1;
                    recip_in    <= depth_q12[17:0];
                    recip_start <= 1'b1;
                    lat_latched <= lat_q12;
                end else begin
                    in_front    <= 1'b0;
                    spr_visible <= 1'b0;
                end

                // Chase if > 0.75 cells away; melee attack if closer
                if (manhattan_dist > 18'd3072) begin
                    if (ex_free) e_x <= next_ex;
                    if (ey_free) e_y <= next_ey;
                end else if (atk_cd == 6'd0 && health > 7'd0) begin
                    health <= (health >= 7'd10) ? (health - 7'd10) : 7'd0;
                    atk_cd <= 6'd60;
                end

                // Hitscan shooting
                if (fire_pulse && fire_cd == 4'd0 && ammo > 7'd0 && health > 7'd0) begin
                    ammo    <= ammo - 7'd1;
                    fire_cd <= 4'd10;
                    if (hit_center) begin
                        hit_cd <= 3'd5;
                        if (e_hp > 3'd1) begin
                            e_hp <= e_hp - 3'd1;
                        end else begin
                            score <= score + 14'd100;
                            ammo  <= (ammo >= 7'd92) ? 7'd99 : (ammo + 7'd7);
                            e_hp  <= 3'd3;
                            e_x   <= spawn_x;
                            e_y   <= spawn_y;
                        end
                    end
                end
            end

            if (recip_valid && in_front) begin
                spr_visible <= 1'b1;
                spr_h       <= (raw_h > 28'd480) ? 9'd480 : raw_h[8:0];
                spr_sx      <= 12'sd320 + sx_off[11:0];
            end
        end
    end

endmodule
