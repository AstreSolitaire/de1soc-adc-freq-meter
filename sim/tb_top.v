// ============================================================================
// tb_top.v —— 顶层功能仿真
// ----------------------------------------------------------------------------
// 用虚拟方波源模拟"JP1 输出经杜邦线接到 ADC_IN0"的物理回路：
//   vcode = 方波（3.3V -> 码值 3300，0V -> 码值 0）
// 三个测试项（仿真参数 M=2、TIMEOUT=2^18 以缩短仿真时间）：
//   1) 6250Hz 方波  -> 期望 freq_hz ≈ 6250（±4%）
//   2) 3125Hz 方波  -> 期望 freq_hz ≈ 3125（±4%）
//   3) 信号消失     -> 超时后 freq_hz = 0
// 另校验 sig_gen 输出（SW=0 时周期 80us = 12500Hz）。
// ============================================================================
`timescale 1ns/1ps

module tb_top;

    reg         clk = 1'b0;
    always #10 clk = ~clk;               // 50MHz

    reg  [3:0]  KEY = 4'b1111;
    reg  [9:0]  SW  = 10'd0;
    wire [9:0]  LEDR;
    wire [6:0]  HEX0, HEX1, HEX2, HEX3, HEX4, HEX5;
    wire        ADC_CS_N, ADC_SCLK, ADC_DIN, GPIO_SIG;
    wire        ADC_DOUT;

    // 仿真用缩短参数：M=2 个周期平均，超时 2^18 周期
    de1soc_top #(
        .M_PERIODS  (2),
        .TIMEOUT_CYC(27'd262144)
    ) dut (
        .CLOCK_50 (clk),
        .KEY      (KEY),
        .SW       (SW),
        .LEDR     (LEDR),
        .HEX0     (HEX0),
        .HEX1     (HEX1),
        .HEX2     (HEX2),
        .HEX3     (HEX3),
        .HEX4     (HEX4),
        .HEX5     (HEX5),
        .ADC_CS_N (ADC_CS_N),
        .ADC_SCLK (ADC_SCLK),
        .ADC_DIN  (ADC_DIN),
        .ADC_DOUT (ADC_DOUT),
        .GPIO_SIG (GPIO_SIG)
    );

    //----------------------------------------------------------------------
    // 虚拟输入方波（模拟物理回路：JP1 -> 杜邦线 -> ADC_IN0）
    //----------------------------------------------------------------------
    reg  vhigh = 1'b1;
    real virt_half_ns = 80000.0;         // 半周期 80us -> 频率 6250Hz
    initial forever #(virt_half_ns) vhigh = ~vhigh;
    wire [11:0] vcode = vhigh ? 12'd3300 : 12'd0;

    ltc2308_model u_model (
        .cs_n  (ADC_CS_N),
        .sclk  (ADC_SCLK),
        .din   (ADC_DIN),
        .vcode (vcode),
        .dout  (ADC_DOUT)
    );

    //----------------------------------------------------------------------
    // 记分与辅助任务
    //----------------------------------------------------------------------
    integer errors = 0;

    task wait_valid(input integer max_cycles);
        begin : w
            integer i;
            for (i = 0; i < max_cycles; i = i + 1) begin
                @(posedge clk);
                if (dut.freq_valid) disable w;
            end
            $display("TB: *** TIMEOUT waiting freq_valid ***");
            errors = errors + 1;
        end
    endtask

    task check_freq(input integer lo, input integer hi);
        begin
            if ((dut.freq_hz < lo) || (dut.freq_hz > hi)) begin
                $display("TB: FAIL freq=%0d expected %0d..%0d", dut.freq_hz, lo, hi);
                errors = errors + 1;
            end else begin
                $display("TB: PASS freq=%0d Hz (expected %0d..%0d)", dut.freq_hz, lo, hi);
            end
        end
    endtask

    // sig_gen 输出周期校验（SW=0：半周期 2000 cycle = 40us）
    real t1, t2;
    initial begin
        @(posedge GPIO_SIG); t1 = $realtime;
        @(posedge GPIO_SIG); t2 = $realtime;
        $display("TB: GPIO_SIG period = %0.1f ns (expect 80000)", t2 - t1);
        if ((t2 - t1 < 79000.0) || (t2 - t1 > 81000.0)) begin
            $display("TB: FAIL GPIO_SIG period");
            errors = errors + 1;
        end
    end

    //----------------------------------------------------------------------
    // 主测试序列
    //----------------------------------------------------------------------
    initial begin
        $dumpfile("tb_top.vcd");
        $dumpvars(0, tb_top);

        KEY[0] = 1'b0;                   // 复位
        #200;
        KEY[0] = 1'b1;                   // 释放复位

        // 测试 1：6250Hz
        wait_valid(200000);
        check_freq(6000, 6500);

        // 测试 2：3125Hz（周期 320us）
        virt_half_ns = 160000.0;
        wait_valid(400000);
        check_freq(3000, 3260);

        // 测试 3：信号消失 -> 超时输出 0
        virt_half_ns = 1.0e12;           // 冻结方波
        wait_valid(600000);
        check_freq(0, 0);

        if (errors == 0) $display("TB: ============ ALL TESTS PASSED ============");
        else             $display("TB: ============ %0d TEST(S) FAILED ============", errors);
        $finish;
    end

    // 看门狗
    initial begin
        #40_000_000;                     // 40ms 仿真上限
        $display("TB: *** GLOBAL SIMULATION TIMEOUT ***");
        $finish;
    end

endmodule
