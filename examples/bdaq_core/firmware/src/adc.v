/**
* ------------------------------------------------------------
* Copyright (c) All rights reserved
* SiLab, Institute of Physics, University of Bonn
* ------------------------------------------------------------
*/
`default_nettype none
`timescale 1ps / 1ps

`include "adc_core.v"

module adc #(
    parameter integer BASEADDR  = 32'h0000,
    parameter integer HIGHADDR  = 32'h0000,
    parameter integer ABUSWIDTH = 16
) (
    input wire                 BUS_CLK,
    input wire                 BUS_RST,
    input wire [ABUSWIDTH-1:0] BUS_ADD,
    inout wire [          7:0] io_BUS_DATA,
    input wire                 BUS_RD,
    input wire                 BUS_WR,

    output wire [          2:0] NTC_MUX
);

    wire IP_RD, IP_WR;
    wire [ABUSWIDTH-1:0] IP_ADD;
    wire [7:0] IP_DATA_IN;
    wire [7:0] IP_DATA_OUT;

    bus_to_ip #(
        .BASEADDR (BASEADDR),
        .HIGHADDR (HIGHADDR),
        .ABUSWIDTH(ABUSWIDTH)
    ) inst_bus_to_ip (
        .BUS_RD  (BUS_RD),
        .BUS_WR  (BUS_WR),
        .BUS_ADD (BUS_ADD),
        .BUS_DATA(io_BUS_DATA),

        .IP_RD      (IP_RD),
        .IP_WR      (IP_WR),
        .IP_ADD     (IP_ADD),
        .IP_DATA_IN (IP_DATA_IN),
        .IP_DATA_OUT(IP_DATA_OUT)
    );

    adc_core #(
        .ABUSWIDTH(ABUSWIDTH)
    ) inst_adc_core (
        .BUS_CLK     (BUS_CLK),
        .BUS_RST     (BUS_RST),
        .BUS_ADD     (IP_ADD),
        .BUS_DATA_IN (IP_DATA_IN),
        .BUS_RD      (IP_RD),
        .BUS_WR      (IP_WR),
        .BUS_DATA_OUT(IP_DATA_OUT),

        .NTC_MUX(NTC_MUX)
    );

endmodule
