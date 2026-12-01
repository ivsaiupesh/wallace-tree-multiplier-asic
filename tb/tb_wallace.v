`timescale 1ns/1ps

module tb_wallace;
    reg  [7:0]  a;
    reg  [7:0]  b;
    wire [15:0] mul_out;

    integer i, j;
    integer errors;
    reg [15:0] expected;

    wallace_tree_multiplier dut (
        .a(a),
        .b(b),
        .mul_out(mul_out)
    );

    initial begin
        errors = 0;
        for (i = 0; i < 256; i = i + 1) begin
            for (j = 0; j < 256; j = j + 1) begin
                a = i[7:0];
                b = j[7:0];
                #1;
                expected = a * b;
                if (mul_out !== expected) begin
                    if (errors < 10) begin
                        $display("FAIL: a=%0d b=%0d got=%0d expected=%0d", a, b, mul_out, expected);
                    end
                    errors = errors + 1;
                end
            end
        end
        if (errors == 0) begin
            $display("PASS: All 65536 (8x8) multiplication test cases matched!");
        end else begin
            $display("TOTAL ERRORS: %0d", errors);
            $fatal(1);
        end
        $finish;
    end
endmodule
