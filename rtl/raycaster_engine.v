`timescale 1ns / 1ps

module raycaster_engine(
    input  wire               clk,
    input  wire               rst,
    input  wire               start_frame,
    input  wire        [15:0] pos_x,
    input  wire        [15:0] pos_y,
    input  wire signed [15:0] dir_x,
    input  wire signed [15:0] dir_y,
    input  wire signed [15:0] plane_x,
    input  wire signed [15:0] plane_y,
    output reg                done,
    output reg                col_we,
    output reg         [9:0]  col_wr_addr,
    output reg         [30:0] col_wr_data // {side[0], tex_id[2:0], tex_x[5:0], tex_step[11:0], height[8:0]}
);
    localparam [17:0] DIST_MAX = 18'h3FFFF;
    localparam [3:0]
        S_IDLE      = 4'd0,
        S_CAM_READ  = 4'd1,
        S_RAY_X     = 4'd2,
        S_RAY_Y     = 4'd3,
        S_RECIP_X   = 4'd4,
        S_WAIT_RX   = 4'd5,
        S_RECIP_Y   = 4'd6,
        S_WAIT_RY   = 4'd7,
        S_DDA_STEP  = 4'd8,
        S_DDA_CHECK = 4'd9,
        S_WAIT_RH   = 4'd10,
        S_WRITE_COL = 4'd11;

    reg [3:0] state;
    (* ram_style = "block" *) reg signed [15:0] cam_x_lut [0:639];
    (* ram_style = "block" *) reg        [7:0]  maze      [0:255];

    initial begin
        $readmemh("cam_x_lut.mem", cam_x_lut);
        $readmemh("maze.mem",      maze);
    end

    reg         recip_start;
    reg  [17:0] recip_in;
    wire        recip_valid;
    wire [17:0] recip_out;

    recip_unit u_recip (
        .clk   (clk),
        .reset (rst),
        .start (recip_start),
        .x_in  (recip_in),
        .valid (recip_valid),
        .y_out (recip_out)
    );

    reg signed [15:0] cam_x;
    reg signed [15:0] ray_dx;
    reg signed [15:0] ray_dy;
    reg        [3:0]  map_x;
    reg        [3:0]  map_y;
    reg        [9:0]  col;
    reg               side;
    reg               step_x_neg, step_y_neg;
    reg        [12:0] dist_edge_x, dist_edge_y;
    reg        [4:0]  step_cnt;
    reg        [17:0] delta_x, delta_y, side_x, side_y;
    reg        [7:0]  maze_val;
    reg        [8:0]  height;

    // Texture registers
    reg        [17:0] perp_dist_reg;
    reg        [2:0]  tex_id;
    reg        [5:0]  tex_x_reg;
    reg        [11:0] tex_step_reg;

    wire [11:0] frac_x = pos_x[11:0];
    wire [11:0] frac_y = pos_y[11:0];

    wire [15:0] abs_dx  = ray_dx[15] ? (-ray_dx) : ray_dx;
    wire [15:0] abs_dy  = ray_dy[15] ? (-ray_dy) : ray_dy;
    wire [30:0] prod_sx = dist_edge_x * recip_out;
    wire [30:0] prod_sy = dist_edge_y * recip_out;
    wire [17:0] init_sx = (prod_sx + 31'd2048) >> 12;
    wire [17:0] init_sy = (prod_sy + 31'd2048) >> 12;

    wire signed [31:0] prod_rx = plane_x * cam_x;
    wire signed [31:0] prod_ry = plane_y * cam_x;
    wire signed [15:0] rx_add  = (prod_rx + 32'sd8192) >>> 14;
    wire signed [15:0] ry_add  = (prod_ry + 32'sd8192) >>> 14;

    wire       step_x_wins = (side_x < side_y);
    wire [3:0] next_map_x  = step_x_wins ? (step_x_neg ? (map_x - 4'd1) : (map_x + 4'd1)) : map_x;
    wire [3:0] next_map_y  = step_x_wins ? map_y : (step_y_neg ? (map_y - 4'd1) : (map_y + 4'd1));

    wire [17:0] perp_dist_hit = side ? (side_y - delta_y) : (side_x - delta_x);
    wire [27:0] prod_h        = 28'd480 * recip_out;
    wire [13:0] raw_h         = (prod_h + 28'd8192) >> 14;
    wire [8:0]  clamped_h     = (raw_h > 14'd480) ? 9'd480 : raw_h[8:0];

    // Texture X coordinate
    wire signed [15:0] hit_ray_d   = side ? ray_dx : ray_dy;
    wire signed [34:0] hit_prod    = $signed({1'b0, perp_dist_reg}) * hit_ray_d;
    wire        [11:0] wall_x_frac = (side ? pos_x[11:0] : pos_y[11:0]) + hit_prod[25:14];
    wire        [5:0]  tex_x_raw   = wall_x_frac[11:6];
    wire               flip_tex_x  = (!side && !ray_dx[15] && (ray_dx != 16'sd0)) || (side && ray_dy[15]);
    wire        [5:0]  tex_x_calc  = flip_tex_x ? (6'd63 - tex_x_raw) : tex_x_raw;

    // Texture vertical step: (64 / 480) * perp_dist in Q2.10
    wire [31:0] tex_step_prod    = perp_dist_reg * 14'd8738;
    wire [13:0] tex_step_shifted = tex_step_prod[31:18];
    wire [11:0] tex_step_clamped = (tex_step_shifted > 14'd4095) ? 12'd4095 : tex_step_shifted[11:0];

    always @(posedge clk) begin
        if (rst) begin
            state         <= S_IDLE;
            done          <= 1'b1;
            col_we        <= 1'b0;
            col_wr_addr   <= 10'd0;
            col_wr_data   <= 31'd0;
            col           <= 10'd0;
            recip_start   <= 1'b0;
            recip_in      <= 18'd0;
            perp_dist_reg <= 18'd0;
            tex_id        <= 3'd0;
            tex_x_reg     <= 6'd0;
            tex_step_reg  <= 12'd0;
        end else begin
            col_we      <= 1'b0;
            recip_start <= 1'b0;

            case (state)
                S_IDLE: begin
                    done <= 1'b1;
                    if (start_frame) begin
                        done  <= 1'b0;
                        col   <= 10'd0;
                        state <= S_CAM_READ;
                    end
                end

                S_CAM_READ: begin
                    cam_x <= cam_x_lut[col];
                    state <= S_RAY_X;
                end

                S_RAY_X: begin
                    ray_dx   <= dir_x + rx_add;
                    map_x    <= pos_x[15:12];
                    map_y    <= pos_y[15:12];
                    step_cnt <= 5'd0;
                    state    <= S_RAY_Y;
                end

                S_RAY_Y: begin
                    ray_dy <= dir_y + ry_add;
                    state  <= S_RECIP_X;
                end

                S_RECIP_X: begin
                    if (ray_dx == 16'sd0) begin
                        step_x_neg <= 1'b0;
                        delta_x    <= DIST_MAX;
                        side_x     <= DIST_MAX;
                        state      <= S_RECIP_Y;
                    end else begin
                        step_x_neg  <= ray_dx[15];
                        dist_edge_x <= ray_dx[15] ? {1'b0, frac_x} : (13'd4096 - {1'b0, frac_x});
                        recip_in    <= {2'b00, abs_dx};
                        recip_start <= 1'b1;
                        state       <= S_WAIT_RX;
                    end
                end

                S_WAIT_RX: begin
                    if (recip_valid) begin
                        delta_x <= recip_out;
                        side_x  <= init_sx;
                        state   <= S_RECIP_Y;
                    end
                end

                S_RECIP_Y: begin
                    if (ray_dy == 16'sd0) begin
                        step_y_neg <= 1'b0;
                        delta_y    <= DIST_MAX;
                        side_y     <= DIST_MAX;
                        state      <= S_DDA_STEP;
                    end else begin
                        step_y_neg  <= ray_dy[15];
                        dist_edge_y <= ray_dy[15] ? {1'b0, frac_y} : (13'd4096 - {1'b0, frac_y});
                        recip_in    <= {2'b00, abs_dy};
                        recip_start <= 1'b1;
                        state       <= S_WAIT_RY;
                    end
                end

                S_WAIT_RY: begin
                    if (recip_valid) begin
                        delta_y <= recip_out;
                        side_y  <= init_sy;
                        state   <= S_DDA_STEP;
                    end
                end

                S_DDA_STEP: begin
                    if (step_x_wins) begin
                        side_x <= side_x + delta_x;
                        map_x  <= next_map_x;
                        side   <= 1'b0;
                    end else begin
                        side_y <= side_y + delta_y;
                        map_y  <= next_map_y;
                        side   <= 1'b1;
                    end
                    maze_val <= maze[{next_map_y, next_map_x}];
                    state    <= S_DDA_CHECK;
                end

                S_DDA_CHECK: begin
                    if (maze_val != 8'd0) begin
                        perp_dist_reg <= perp_dist_hit;
                        tex_id        <= maze_val[2:0] - 3'd1; // maze 1..8 -> tex 0..7
                        recip_in      <= perp_dist_hit;
                        recip_start   <= 1'b1;
                        state         <= S_WAIT_RH;
                    end else if (step_cnt == 5'd31) begin
                        side          <= 1'b0;
                        perp_dist_reg <= DIST_MAX;
                        tex_id        <= 3'd0;
                        recip_in      <= DIST_MAX;
                        recip_start   <= 1'b1;
                        state         <= S_WAIT_RH;
                    end else begin
                        step_cnt <= step_cnt + 5'd1;
                        state    <= S_DDA_STEP;
                    end
                end

                S_WAIT_RH: begin
                    if (recip_valid) begin
                        height       <= clamped_h;
                        tex_x_reg    <= tex_x_calc;
                        tex_step_reg <= tex_step_clamped;
                        state        <= S_WRITE_COL;
                    end
                end

                S_WRITE_COL: begin
                    col_we      <= 1'b1;
                    col_wr_addr <= col;
                    col_wr_data <= {side, tex_id, tex_x_reg, tex_step_reg, height};
                    if (col == 10'd639) begin
                        state <= S_IDLE;
                    end else begin
                        col   <= col + 10'd1;
                        state <= S_CAM_READ;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end
endmodule