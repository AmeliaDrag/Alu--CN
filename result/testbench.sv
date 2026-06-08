`timescale 1ns/1ps

module alu_tb;

    reg        clk, rst, start;
    reg  [3:0] op;
    reg  [7:0] inbus;
    wire [7:0] outbus;
    wire       done, Z, N, V;

    alu_top dut (
        .clk(clk), .rst(rst), .start(start),
        .op(op), .inbus(inbus),
        .outbus(outbus), .done(done), .Z(Z), .N(N), .V(V)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    task run_op;
        input [3:0] operation;
        input [7:0] M_val;
        input [7:0] Q_val;
    begin
        @(negedge clk); rst = 1;
        @(negedge clk); rst = 0; op = operation; inbus = M_val; start = 1;
        @(negedge clk); start = 0;
        @(negedge clk); inbus = Q_val;
        @(negedge clk);
        while (!done) @(negedge clk);
    end
    endtask

    initial begin
        rst=1; start=0; op=0; inbus=0;
        repeat(2) @(negedge clk);

        $display("--- ALU TESTBENCH ---");

        run_op(4'b0000, 8'd5,  8'd10);
        $display("ADD  10+5   | out=%0d  Z=%b N=%b V=%b  (expect 15)", $signed(outbus), Z, N, V);

        run_op(4'b0000, 8'd1,  8'd127);
        $display("ADD  127+1  | out=%0d N=%b V=%b  (expect -128 V=1)", $signed(outbus), N, V);

        run_op(4'b0001, 8'd5,  8'd10);
        $display("SUB  10-5   | out=%0d  Z=%b N=%b V=%b  (expect 5)", $signed(outbus), Z, N, V);

        run_op(4'b0001, 8'd1,  8'd0);
        $display("SUB  0-1    | out=%0d N=%b  (expect -1 N=1)", $signed(outbus), N);

        run_op(4'b0010, 8'd4,  8'd3);
        $display("MUL  3*4    | out=%0d  (expect 12)", $signed(outbus));

        run_op(4'b0010, 8'd3,  8'hFE);
        $display("MUL  -2*3   | out=%0d  (expect -6)", $signed(outbus));

        // DIV: primul done=cat (salvat inainte de front), al doilea done=rest
        begin
            reg [7:0] cat_salvat;

            @(negedge clk); rst=1;
            @(negedge clk); rst=0; op=4'b0011; inbus=8'd3; start=1;
            @(negedge clk); start=0;
            @(negedge clk); inbus=8'd10;
            @(negedge clk);
            
            // Bucla monitorizeaza si salveaza valoarea din outbus (catul) 
            // la fiecare pas cat timp done este inca 0
            while (!done) begin
                cat_salvat = outbus;
                @(negedge clk);
            end
            
            // In acest punct done=1, deci outbus s-a comutat pe rest
            $display("DIV  10/3   | cat=%0d   (expect 3)", cat_salvat);
            $display("DIV  10/3   | rest=%0d  (expect 1)", outbus);
        end

        run_op(4'b0100, 8'hFF, 8'h0F);
        $display("AND  FF&0F  | out=0x%h  (expect 0x0f)", outbus);

        run_op(4'b0101, 8'h0F, 8'hF0);
        $display("OR   F0|0F  | out=0x%h  (expect 0xff)", outbus);

        run_op(4'b0110, 8'hFF, 8'hFF);
        $display("XOR  FF^FF  | out=0x%h Z=%b  (expect 0x00 Z=1)", outbus, Z);

        run_op(4'b0111, 8'd3,  8'h01);
        $display("SHL  01<<3  | out=0x%h  (expect 0x08)", outbus);

        run_op(4'b1000, 8'd1,  8'h80);
        $display("SHR  80>>1  | out=0x%h  (expect 0x40)", outbus);

        $display("--- DONE ---");
        $finish;
    end
endmodule