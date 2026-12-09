/**
 * ------------------------------------------------------------
 * Copyright (c) All rights reserved
 * SiLab, Physics Institute, University of Bonn
 * ------------------------------------------------------------
 */
`timescale 1ns / 1ps
`include "i2c/i2c.v"
`include "utils/clock_divider.v"

// XADC
`include "adc.v"


module bdaq_core_core(
        input wire RESET_N,

        // clocks from PLL clock buffers
        input wire BUS_CLK,
        input wire PLL_LOCKED,

        input wire          BUS_RST,
        input wire  [31:0]  BUS_ADD,
        inout wire  [7:0]   BUS_DATA,
        input wire          BUS_RD,
        input wire          BUS_WR,

        input wire          FIFO_READY,
        output reg          FIFO_VALID,
        output reg [31:0]   FIFO_DATA,

        input wire [7:0] GPIO1,

        output wire [7:0] OUT0,
        input wire [7:0] IN0,

        output wire [31:0] OUT1,
        input wire [31:0] IN1,

        output wire [31:0] OUT2,
        input wire [31:0] IN2,

        inout wire I2C_SDA,
        inout wire I2C_SCL,

        output wire [2:0] NTC_MUX

    );

    /* -------  MODULE ADREESSES  ------- */
    localparam BASEADDR = 32'h1020;
    localparam HIGHADDR = 32'h103f;


    /* -------  USER MODULES  ------- */
    gpio #(
        .BASEADDR(BASEADDR),
        .HIGHADDR(HIGHADDR),
        .ABUSWIDTH(32),
        .IO_WIDTH(8),
        .IO_DIRECTION(8'h00) // all 8 bits are considered as outputs
    ) i_gpio1 (
        .BUS_CLK(BUS_CLK),
        .BUS_RST(BUS_RST),
        .BUS_ADD(BUS_ADD),
        .BUS_DATA(BUS_DATA[7:0]),
        .BUS_RD(BUS_RD),
        .BUS_WR(BUS_WR),
        .IO(GPIO1)
    );

    /* -------  MODULE ADREESSES  ------- */
    localparam OUT0_BASEADDR = 32'h1040;
    localparam OUT0_HIGHADDR = 32'h105f;


    /* -------  USER MODULES  ------- */
    gpio #(
        .BASEADDR(OUT0_BASEADDR),
        .HIGHADDR(OUT0_HIGHADDR),
        .ABUSWIDTH(32),
        .IO_WIDTH(8),
        .IO_DIRECTION(8'hff) // all 8 bits are considered as outputs
    ) i_gpio_out0 (
        .BUS_CLK(BUS_CLK),
        .BUS_RST(BUS_RST),
        .BUS_ADD(BUS_ADD),
        .BUS_DATA(BUS_DATA[7:0]),
        .BUS_RD(BUS_RD),
        .BUS_WR(BUS_WR),
        .IO(OUT0)
    );

    
    /* -------  MODULE ADREESSES  ------- */
    localparam IN0_BASEADDR = 32'h1060;
    localparam IN0_HIGHADDR = 32'h107f;


    /* -------  USER MODULES  ------- */
    gpio #(
        .BASEADDR(IN0_BASEADDR),
        .HIGHADDR(IN0_HIGHADDR),
        .ABUSWIDTH(32),
        .IO_WIDTH(8),
        .IO_DIRECTION(8'h00) // all 8 bits are considered as input
    ) i_gpio_in0 (
        .BUS_CLK(BUS_CLK),
        .BUS_RST(BUS_RST),
        .BUS_ADD(BUS_ADD),
        .BUS_DATA(BUS_DATA[7:0]),
        .BUS_RD(BUS_RD),
        .BUS_WR(BUS_WR),
        .IO(IN0)
    );


    localparam OUT1_BASEADDR = 32'h1080;
    localparam OUT1_HIGHADDR = 32'h109f;

    gpio #(
        .BASEADDR(OUT1_BASEADDR),
        .HIGHADDR(OUT1_HIGHADDR),
        .ABUSWIDTH(32),
        .IO_WIDTH(32),
        .IO_DIRECTION(32'hffffffff) // all 32 bits outputs
    ) i_gpio_out1 (
        .BUS_CLK(BUS_CLK),
        .BUS_RST(BUS_RST),
        .BUS_ADD(BUS_ADD),
        .BUS_DATA(BUS_DATA[7:0]),
        .BUS_RD(BUS_RD),
        .BUS_WR(BUS_WR),
        .IO(OUT1)
    );

    localparam IN1_BASEADDR = 32'h10a0;
    localparam IN1_HIGHADDR = 32'h10cf;

    gpio #(
        .BASEADDR(IN1_BASEADDR),
        .HIGHADDR(IN1_HIGHADDR),
        .ABUSWIDTH(32),
        .IO_WIDTH(32),
        .IO_DIRECTION(32'h00000000) // all 32 bits inputs
    ) i_gpio_in1 (
        .BUS_CLK(BUS_CLK),
        .BUS_RST(BUS_RST),
        .BUS_ADD(BUS_ADD),
        .BUS_DATA(BUS_DATA[7:0]),
        .BUS_RD(BUS_RD),
        .BUS_WR(BUS_WR),
        .IO(IN1)
    );

    localparam OUT2_BASEADDR = 32'h10d0;
    localparam OUT2_HIGHADDR = 32'h10ff;

    gpio #(
        .BASEADDR(OUT2_BASEADDR),
        .HIGHADDR(OUT2_HIGHADDR),
        .ABUSWIDTH(32),
        .IO_WIDTH(32),
        .IO_DIRECTION(32'hffffffff) // all 32 bits outputs
    ) i_gpio_out2 (
        .BUS_CLK(BUS_CLK),
        .BUS_RST(BUS_RST),
        .BUS_ADD(BUS_ADD),
        .BUS_DATA(BUS_DATA[7:0]),
        .BUS_RD(BUS_RD),
        .BUS_WR(BUS_WR),
        .IO(OUT2)
    );

    localparam IN2_BASEADDR = 32'h1100;
    localparam IN2_HIGHADDR = 32'h111f;

    gpio #(
        .BASEADDR(IN2_BASEADDR),
        .HIGHADDR(IN2_HIGHADDR),
        .ABUSWIDTH(32),
        .IO_WIDTH(32),
        .IO_DIRECTION(32'h00000000) // all 32 bits inputs
    ) i_gpio_in2 (
        .BUS_CLK(BUS_CLK),
        .BUS_RST(BUS_RST),
        .BUS_ADD(BUS_ADD),
        .BUS_DATA(BUS_DATA[7:0]),
        .BUS_RD(BUS_RD),
        .BUS_WR(BUS_WR),
        .IO(IN2)
    );


    localparam I2C_BASEADDR = 32'h1120;   
    localparam I2C_HIGHADDR = 32'h121f;

    wire I2C_CLK;
    clock_divider #(
        .DIVISOR(1333)                    
    ) i_clock_divisor_i2c (
        .CLK(BUS_CLK),
        .RESET(1'b0),
        .CE(),
        .CLOCK(I2C_CLK)
    );

    i2c #(
        .BASEADDR(I2C_BASEADDR),
        .HIGHADDR(I2C_HIGHADDR),
        .ABUSWIDTH(32),
        .MEM_BYTES(32)
    ) i_i2c (
        .BUS_CLK(BUS_CLK),
        .BUS_RST(BUS_RST),
        .BUS_ADD(BUS_ADD),
        .BUS_DATA(BUS_DATA[7:0]),
        .BUS_RD(BUS_RD),
        .BUS_WR(BUS_WR),
        .I2C_CLK(I2C_CLK),
        .I2C_SDA(I2C_SDA),
        .I2C_SCL(I2C_SCL)
    );

    // XADC
    localparam integer ADC_BASEADDR = 32'h1320;
    localparam integer ADC_HIGHADDR = 32'h1420 - 1;

    adc #(
        .BASEADDR (ADC_BASEADDR),
        .HIGHADDR (ADC_HIGHADDR),
        .ABUSWIDTH(32)
    ) inst_adc (
        .BUS_CLK    (BUS_CLK),
        .BUS_RST    (BUS_RST),
        .BUS_ADD    (BUS_ADD),
        .io_BUS_DATA(BUS_DATA[7:0]),
        .BUS_RD     (BUS_RD),
        .BUS_WR     (BUS_WR),

        .NTC_MUX(NTC_MUX)
    );

    wire EN;
    assign EN = GPIO1[0];

    reg [31:0] FIFO_DATA_REG = 0;

    always @(posedge BUS_CLK)
        if(EN) begin
            if(FIFO_READY) begin
                FIFO_DATA <= FIFO_DATA_REG;
                FIFO_DATA_REG <= FIFO_DATA_REG + 1;
                FIFO_VALID <= 1;
            end
        end
        else begin
            FIFO_DATA_REG <= 0;
            FIFO_VALID <= 0;
        end
    

endmodule