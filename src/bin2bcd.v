// ============================================================================
// bin2bcd.v —— 二进制转 BCD（时序双重移位加 3 算法 / Double-Dabble）
// ----------------------------------------------------------------------------
// 20bit 二进制 -> 6 位 BCD 数字（digits[23:20]=十万位 ... digits[3:0]=个位）。
// start 脉冲启动，20 个时钟完成，done 脉冲指示结果有效。
// ============================================================================
module bin2bcd (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    input  wire [19:0] value,
    output reg  [23:0] digits,          // {万位...个位}×... 6 组 4bit BCD
    output reg         done
);

    reg [19:0] sh;                      // 数值移位寄存器
    reg [23:0] bcd;                     // BCD 移位寄存器
    reg [4:0]  cnt;
    reg        busy;

    function [3:0] add3;                // BCD 位 >=5 时 +3
        input [3:0] d;
        begin
            add3 = (d >= 4'd5) ? (d + 4'd3) : d;
        end
    endfunction

    // 本轮加 3 后整体左移一位（sh 最高位进入 bcd 最低位）
    wire [23:0] bcd_a = {add3(bcd[23:20]), add3(bcd[19:16]),
                         add3(bcd[15:12]), add3(bcd[11:8]),
                         add3(bcd[7:4]),  add3(bcd[3:0])};
    wire [43:0] shift_next = {bcd_a[22:0], sh, 1'b0};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sh     <= 20'd0;
            bcd    <= 24'd0;
            cnt    <= 5'd0;
            busy   <= 1'b0;
            digits <= 24'd0;
            done   <= 1'b0;
        end else begin
            done <= 1'b0;
            if (!busy) begin
                if (start) begin
                    sh   <= value;
                    bcd  <= 24'd0;
                    cnt  <= 5'd19;          // 共 20 轮
                    busy <= 1'b1;
                end
            end else begin
                if (cnt == 5'd0) begin
                    digits <= shift_next[43:20];
                    done   <= 1'b1;
                    busy   <= 1'b0;
                end else begin
                    {bcd, sh} <= shift_next;
                    cnt       <= cnt - 5'd1;
                end
            end
        end
    end

endmodule
