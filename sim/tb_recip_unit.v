`timescale 1ns / 1ps

module tb_recip_unit;

    reg         clk = 1'b0;
    reg         rst = 1'b1;
    reg         start = 1'b0;
    reg  [17:0] x_in = 18'd0;
    wire        valid;
    wire [17:0] y_out;

    always #5 clk = ~clk;

    recip_unit dut (
        .clk   (clk),
        .reset   (rst),
        .start (start),
        .x_in  (x_in),
        .valid (valid),
        .y_out (y_out)
    );

 integer fd, status, errors, count;
 reg [17:0] tx, expected_y;
initial begin
errors = 0;
count  = 0;
 repeat (3) @(posedge clk);
  rst = 1'b0;
@(posedge clk);
fd = $fopen("recip_test.mem", "r");
 if (fd == 0) begin
 $display("ERROR");
  $finish;
 end
 while (!$feof(fd)) begin
status = $fscanf(fd, "%h %h\n", tx, expected_y);
 if (status == 2) begin
@(negedge clk);
 x_in  = tx;
 start = 1'b1;
 @(negedge clk);
  start = 1'b0;
 @(posedge valid);
 #1;// #1; prevents a simulation race condition between valid and y_out
 //If the simulator updates valid first, @(posedge valid); in your testbench wakes up immediately at t = 55 ns
 //-before y_out has finished updating.
 //Your if (y_out !== expected_y) check would accidentally read the old y_out from the previous test vector.
 if (y_out !== expected_y) begin
 $display("MISMATCH x=0x%05h: got 0x%05h, expected 0x%05h", tx, y_out, expected_y);
 errors = errors + 1;
   end
 count = count + 1;
   end
   end
 $fclose(fd);
 $finish;
    end

endmodule