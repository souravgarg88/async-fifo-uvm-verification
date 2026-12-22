// Top: two asynchronous clocks (100 MHz write, ~71 MHz read), DUT, UVM test.
`timescale 1ns/1ps
import uvm_pkg::*;
`include "uvm_macros.svh"
import fifo_pkg::*;

module top;
    logic wr_clk, rd_clk;
    initial wr_clk = 0;
    always #5 wr_clk = ~wr_clk;        // 100 MHz
    initial rd_clk = 0;
    always #7 rd_clk = ~rd_clk;        // ~71 MHz, asynchronous to wr_clk

    fifo_if vif (.wr_clk(wr_clk), .rd_clk(rd_clk));

    async_fifo #(.DATA_WIDTH(8), .ADDR_WIDTH(4)) dut (
        .wr_clk   (wr_clk),
        .wr_rst_n (vif.wr_rst_n),
        .wr_en    (vif.wr_en),
        .wr_data  (vif.wr_data),
        .full     (vif.full),
        .rd_clk   (rd_clk),
        .rd_rst_n (vif.rd_rst_n),
        .rd_en    (vif.rd_en),
        .rd_data  (vif.rd_data),
        .empty    (vif.empty)
    );

    initial begin
        vif.wr_rst_n = 0; vif.rd_rst_n = 0;
        repeat (5) @(posedge wr_clk);
        vif.wr_rst_n = 1; vif.rd_rst_n = 1;
    end

    initial begin
        uvm_config_db#(virtual fifo_if)::set(null, "*", "vif", vif);
        run_test("fifo_test");
    end
endmodule
