`timescale 1ns / 1ps

module tb_raycaster_engine;

    reg                clk = 1'b0;
    reg                rst = 1'b1;
    reg                start_frame = 1'b0;
    reg         [15:0] pos_x, pos_y;
    reg  signed [15:0] dir_x, dir_y, plane_x, plane_y;
    wire               done;
    wire               col_we;
    wire        [9:0]  col_wr_addr;
    wire [30:0] engine_col_data;
    // The untextured VGA renderer and reference vectors use side and height only.
    wire [9:0] col_wr_data = {engine_col_data[30], engine_col_data[8:0]};

    always #5 clk = ~clk;

    raycaster_engine dut (
        .clk         (clk),
        .rst         (rst),
        .start_frame (start_frame),
        .pos_x       (pos_x),
        .pos_y       (pos_y),
        .dir_x       (dir_x),
        .dir_y       (dir_y),
        .plane_x     (plane_x),
        .plane_y     (plane_y),
        .done        (done),
        .col_we      (col_we),
        .col_wr_addr (col_wr_addr),
        .col_wr_data (engine_col_data)
    );

    integer fp, fe, sp, se;
    integer pose_idx, col_idx, errors;
    reg [11:0] exp_h;
    reg        exp_side;
    reg [3:0]  exp_mx, exp_my;
    reg [17:0] exp_pdist;

    initial begin
        errors   = 0;
        pose_idx = 0;

        repeat (3) @(posedge clk);
        rst = 1'b0;
        @(posedge clk);

        fp = $fopen("poses.mem", "r");
        fe = $fopen("expected.mem", "r");
        if (fp == 0 || fe == 0) begin
            $display("ERROR: Could not open poses.mem or expected.mem");
            $finish;
        end

        while (!$feof(fp)) begin
            sp = $fscanf(fp, "%h %h %h %h %h %h\n", pos_x, pos_y, dir_x, dir_y, plane_x, plane_y);
            if (sp == 6) begin
                @(negedge clk);
                start_frame = 1'b1;
                @(negedge clk);
                start_frame = 1'b0;

                for (col_idx = 0; col_idx < 640; col_idx = col_idx + 1) begin
                    @(posedge col_we);
                    #1;
                    se = $fscanf(fe, "%h %h %h %h %h\n", exp_h, exp_side, exp_mx, exp_my, exp_pdist);
                    if (col_wr_addr !== col_idx[9:0] || col_wr_data !== {exp_side, exp_h[8:0]}) begin
                        $display("MISMATCH pose=%0d col=%0d: got addr=%0d side=%0d h=%0d | exp side=%0d h=%0d (mx=%0d my=%0d pdist=0x%05h)",
                            pose_idx, col_idx, col_wr_addr, col_wr_data[9], col_wr_data[8:0],
                            exp_side, exp_h[8:0], exp_mx, exp_my, exp_pdist);
                        errors = errors + 1;
                        if (errors >= 10) begin
                            $display("Stopping early after 10 mismatches.");
                            $finish;
                        end
                    end
                end

                @(posedge done);
                pose_idx = pose_idx + 1;
            end
        end

        $fclose(fp);
        $fclose(fe);
        $display("Done: %0d poses (%0d columns) tested, %0d mismatches.", pose_idx, pose_idx * 640, errors);
        $finish;
    end

endmodule