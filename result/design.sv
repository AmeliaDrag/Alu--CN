`timescale 1ns/1ps

module alu_top (
    input  wire        clk, rst, start,
    input  wire [3:0]  op,        
    input  wire [7:0]  inbus,
    output wire [7:0]  outbus,
    output wire        done,
    output wire        Z, N, V
);
    wire [24:0] ctrl; 
    wire q0, q1_b, div_sign, a_sign;
    wire mul_cnt_zero, div_cnt_zero;
    wire mul_op, div_op, logic_op;
 
    alu_control ctrl_unit (
        .clk(clk), .rst(rst), .start(start), .op(op),
        .q0(q0), .q1_b(q1_b), .div_sign(div_sign), .a_sign(a_sign),
        .mul_cnt_zero(mul_cnt_zero), .div_cnt_zero(div_cnt_zero),
        .ctrl(ctrl), .done(done),
        .mul_op(mul_op), .div_op(div_op), .logic_op(logic_op)
    );
    alu_datapath dp_unit (
        .clk(clk), .rst(rst), .inbus(inbus), .op(op), .ctrl(ctrl),
        .q0(q0), .q1_b(q1_b), .div_sign(div_sign), .a_sign(a_sign),
        .mul_cnt_zero(mul_cnt_zero), .div_cnt_zero(div_cnt_zero),
        .outbus(outbus), .Z(Z), .N(N), .V(V)
    );
endmodule


module alu_control (
    input  wire        clk, rst, start,
    input  wire [3:0]  op,
    input  wire        q0, q1_b, div_sign, a_sign,
    input  wire        mul_cnt_zero, div_cnt_zero,
    output reg [24:0]  ctrl,
    output reg         done,
    output wire        mul_op, div_op, logic_op
);
    assign mul_op   = (op == 4'b0010);
    assign div_op   = (op == 4'b0011);
    assign logic_op = (op[3:2] == 2'b01) || (op == 4'b1000);

    localparam ST_IDLE     = 4'd0,
               ST_LOAD_M   = 4'd1,
               ST_LOAD_Q   = 4'd2,
               ST_ADD_SUB  = 4'd3,
               ST_MUL_CHK  = 4'd4,
               ST_MUL_ADD  = 4'd5,
               ST_MUL_SUB  = 4'd6,
               ST_MUL_SHR  = 4'd7,
               ST_DIV_SHL  = 4'd8,
               ST_DIV_ADD  = 4'd9,
               ST_DIV_CORR = 4'd10,
               ST_DIV_OUTQ = 4'd11,
               ST_DIV_OUTR = 4'd12,
               ST_OUT      = 4'd13,
               ST_LOGIC    = 4'd14;

    reg [3:0] state, next_state;

    always @(posedge clk or posedge rst)
        if (rst) state <= ST_IDLE;
        else     state <= next_state;

    always @(*) begin
        next_state = state;
        case (state)
            ST_IDLE:    if (start) next_state = ST_LOAD_M;
            ST_LOAD_M:  next_state = ST_LOAD_Q;
            ST_LOAD_Q:
                if      (logic_op) next_state = ST_LOGIC;
                else if (mul_op)   next_state = ST_MUL_CHK;
                else if (div_op)   next_state = ST_DIV_SHL;
                else               next_state = ST_ADD_SUB;
            ST_ADD_SUB: next_state = ST_OUT;
            ST_MUL_CHK: if      (q0 == q1_b) next_state = ST_MUL_SHR;
                        else if (q0 & ~q1_b)  next_state = ST_MUL_SUB;
                        else                  next_state = ST_MUL_ADD;
            ST_MUL_ADD: next_state = ST_MUL_SHR;
            ST_MUL_SUB: next_state = ST_MUL_SHR;
            ST_MUL_SHR: next_state = mul_cnt_zero ? ST_OUT : ST_MUL_CHK;
            ST_DIV_SHL: next_state = ST_DIV_ADD;
            ST_DIV_ADD: next_state = div_cnt_zero ? ST_DIV_CORR : ST_DIV_SHL;
            ST_DIV_CORR: next_state = ST_DIV_OUTQ;
            ST_DIV_OUTQ: next_state = ST_DIV_OUTR;
            ST_DIV_OUTR: next_state = ST_IDLE;
            ST_LOGIC:   next_state = ST_OUT;
            ST_OUT:     next_state = ST_IDLE;
        endcase
    end

    always @(*) begin
        ctrl = 25'b0;
        done = 1'b0;
        case (state)
            ST_LOAD_M: ctrl[0] = 1;

            ST_LOAD_Q: begin
                ctrl[1]  = 1;   // ld_Q
                ctrl[3]  = 1;   // clr_A
                ctrl[7]  = 1;   // init_cnt
                ctrl[13] = 1;   // clr_q1b
            end

            ST_ADD_SUB: begin
                ctrl[2]   = 1;
                ctrl[20]  = 1;
                ctrl[9:8] = (op == 4'b0001) ? 2'b01 : 2'b00;
            end

            ST_MUL_ADD: begin ctrl[2]=1; ctrl[9:8]=2'b00; end
            ST_MUL_SUB: begin ctrl[2]=1; ctrl[9:8]=2'b01; end
            ST_MUL_SHR: begin ctrl[5]=1; ctrl[12]=1; ctrl[6]=1; end

            ST_DIV_SHL: ctrl[4] = 1;  // shl_AQ

            ST_DIV_ADD: begin
                ctrl[2]   = 1;  // ld_A
                ctrl[6]   = 1;  // dec_cnt
                ctrl[15]  = 1;  // set_q0
                ctrl[9:8] = div_sign ? 2'b00 : 2'b01; // neg->add, pos->sub
            end

            ST_DIV_CORR: begin
                if (a_sign) begin ctrl[2]=1; ctrl[9:8]=2'b00; end
            end

            ST_DIV_OUTQ: begin ctrl[11:10]=2'b01; done=0; end
            ST_DIV_OUTR: begin ctrl[11:10]=2'b00; done=1; end

            ST_LOGIC: begin
                ctrl[2]=1; ctrl[9:8]=2'b10; ctrl[19:16]=op;
            end

            ST_OUT: begin
                ctrl[11:10] = mul_op ? 2'b01 : 2'b00;
                ctrl[20]    = 1;
                done        = 1;
            end
        endcase
    end
endmodule


module alu_datapath (
    input  wire        clk, rst,
    input  wire [7:0]  inbus,
    input  wire [3:0]  op,
    input  wire [24:0] ctrl,
    output wire        q0, q1_b, div_sign, a_sign,
    output wire        mul_cnt_zero, div_cnt_zero,
    output reg  [7:0]  outbus,
    output reg         Z, N, V
);
    wire ld_M       = ctrl[0];
    wire ld_Q       = ctrl[1];
    wire ld_A       = ctrl[2];
    wire clr_A      = ctrl[3];
    wire shl_AQ     = ctrl[4];
    wire shr_AQ     = ctrl[5];
    wire dec_cnt    = ctrl[6];
    wire init_cnt   = ctrl[7];
    wire [1:0] sel_A   = ctrl[9:8];
    wire [1:0] sel_out = ctrl[11:10];
    wire ld_q1b     = ctrl[12];
    wire clr_q1b    = ctrl[13];
    wire set_q0     = ctrl[15];
    wire [3:0] logic_sel = ctrl[19:16];
    wire add_sub_op = ctrl[20];

    reg [7:0] A, Q, M;
    reg        q1_bit;
    reg [3:0] count;
    reg [7:0] Q_saved, M_saved;

    assign q0           = Q[0];
    assign q1_b         = q1_bit;
    assign div_sign     = A[7];  // combinational semn A curent (dupa shift)
    assign a_sign       = A[7];
    assign mul_cnt_zero = (count == 4'd1);
    assign div_cnt_zero = (count == 4'd0);

    wire [7:0] alu_op_a = add_sub_op ? Q : A;
    wire [7:0] alu_op_b = (sel_A == 2'b01) ? (~M + 8'd1) : M;
    wire [7:0] sum_sub  = alu_op_a + alu_op_b;

    reg [7:0] logic_res;
    always @(*) begin
        case (logic_sel)
            4'b0100: logic_res = Q & M;
            4'b0101: logic_res = Q | M;
            4'b0110: logic_res = Q ^ M;
            4'b0111: logic_res = Q << M[2:0];
            4'b1000: logic_res = Q >> M[2:0];
            default: logic_res = 8'b0;
        endcase
    end

    // CORECTIE: Pentru impartire avem nevoie de 8 iteratii complete (de la 8 la 0)
    always @(posedge clk or posedge rst) begin
        if (rst)           count <= 4'd0;
        else if (init_cnt) count <= 4'd8; 
        else if (dec_cnt)  count <= count - 4'd1;
    end

    always @(posedge clk or posedge rst) begin
        if (rst) begin Q_saved<=0; M_saved<=0; end
        else if (ld_A && add_sub_op) begin Q_saved<=Q; M_saved<=M; end
    end

    always @(posedge clk or posedge rst) begin
        if (rst)       M <= 8'd0;
        else if (ld_M) M <= inbus;
    end

    // Registrul A
    always @(posedge clk or posedge rst) begin
        if (rst)
            A <= 8'd0;
        else if (clr_A)
            A <= 8'd0;
        else if (ld_A) begin
            if (sel_A == 2'b10) A <= logic_res;
            else                A <= sum_sub;
        end
        else if (shl_AQ) A <= {A[6:0], Q[7]};
        else if (shr_AQ) A <= {A[7], A[7:1]};
    end

    // Registrul Q
    always @(posedge clk or posedge rst) begin
        if (rst)
            Q <= 8'd0;
        else if (ld_Q)
            Q <= inbus;
        else if (shl_AQ)
            Q <= {Q[6:0], 1'b0};
        else if (shr_AQ)
            Q <= {A[0], Q[7:1]};
            
        if (!rst && set_q0) Q[0] <= ~sum_sub[7];
    end

    always @(posedge clk or posedge rst) begin
        if (rst)          q1_bit <= 1'b0;
        else if (clr_q1b) q1_bit <= 1'b0;
        else if (ld_q1b)  q1_bit <= Q[0];
    end

    always @(*) begin
        case (sel_out)
            2'b01:   outbus = Q;
            default: outbus = A;
        endcase
    end

    always @(*) begin
        Z = (outbus == 8'd0);
        N = outbus[7];
        if (add_sub_op) begin
            if (op == 4'b0000)
                V = (Q_saved[7] == M_saved[7]) && (A[7] != Q_saved[7]);
            else if (op == 4'b0001)
                V = (Q_saved[7] != M_saved[7]) && (A[7] != Q_saved[7]);
            else V = 1'b0;
        end else V = 1'b0;
    end
endmodule