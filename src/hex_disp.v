// ============================================================================
// hex_disp.v —— 七段数码管译码与显示
// ----------------------------------------------------------------------------
// DE1-SoC 的 6 位数码管（HEX5~HEX0）每一段都有独立 FPGA 引脚（静态驱动，
// 无位选扫描线），故采用静态译码；段选低电平点亮。
// 自动消隐前导 0：000123 显示为 "123"，全 0 显示 "0"。
// 若目标板（如某些实验箱）是共段选线+位选的动态扫描结构，可将本模块改为
// 扫描输出，原理相同。
// ============================================================================
module hex_disp (
    input  wire [23:0] digits,           // 6 组 BCD：[23:20]十万位 ... [3:0]个位
    input  wire        dbg,              // 调试模式：显示 16bit 原始帧
    input  wire [15:0] dbg_frame,
    output wire [6:0]  hex5,             // 段选，低电平有效，{g,f,e,d,c,b,a}
    output wire [6:0]  hex4,
    output wire [6:0]  hex3,
    output wire [6:0]  hex2,
    output wire [6:0]  hex1,
    output wire [6:0]  hex0
);

    wire [3:0] d5 = digits[23:20];
    wire [3:0] d4 = digits[19:16];
    wire [3:0] d3 = digits[15:12];
    wire [3:0] d2 = digits[11:8];
    wire [3:0] d1 = digits[7:4];
    wire [3:0] d0 = digits[3:0];

    // 前导 0 消隐链
    wire bz5 = (d5 == 4'd0);
    wire bz4 = bz5 && (d4 == 4'd0);
    wire bz3 = bz4 && (d3 == 4'd0);
    wire bz2 = bz3 && (d2 == 4'd0);
    wire bz1 = bz2 && (d1 == 4'd0);      // 个位 d0 永不消隐

    function [6:0] seg7;                 // 共阴段码表（低电平点亮）
        input [3:0] d;
        input       blank;
        begin
            case (d)
                4'd0: seg7 = 7'b1000000;
                4'd1: seg7 = 7'b1111001;
                4'd2: seg7 = 7'b0100100;
                4'd3: seg7 = 7'b0110000;
                4'd4: seg7 = 7'b0011001;
                4'd5: seg7 = 7'b0010010;
                4'd6: seg7 = 7'b0000010;
                4'd7: seg7 = 7'b1111000;
                4'd8: seg7 = 7'b0000000;
                4'd9: seg7 = 7'b0010000;
                4'hA: seg7 = 7'b0001000;
                4'hB: seg7 = 7'b0000011;
                4'hC: seg7 = 7'b1000110;
                4'hD: seg7 = 7'b0100001;
                4'hE: seg7 = 7'b0000110;
                4'hF: seg7 = 7'b0001110;
                default: seg7 = 7'b1111111;
            endcase
            if (blank) seg7 = 7'b1111111;
        end
    endfunction

    // 调试模式：HEX5..HEX2 显示 16bit 帧的 4 个十六进制位，HEX1/0 熄灭
    assign hex5 = dbg ? seg7(dbg_frame[15:12], 1'b0) : seg7(d5, bz5);
    assign hex4 = dbg ? seg7(dbg_frame[11:8],  1'b0) : seg7(d4, bz4);
    assign hex3 = dbg ? seg7(dbg_frame[7:4],   1'b0) : seg7(d3, bz3);
    assign hex2 = dbg ? seg7(dbg_frame[3:0],   1'b0) : seg7(d2, bz2);
    assign hex1 = dbg ? 7'b1111111 : seg7(d1, bz1);
    assign hex0 = dbg ? 7'b1111111 : seg7(d0, 1'b0);

endmodule
