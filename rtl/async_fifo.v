//-----------------------------------------------------------------------------
// async_fifo.v
// Asynchronous FIFO with independent write/read clocks (CDC design).
//
// Key idea: binary pointers never cross clock domains directly, because
// several bits can change at once and the receiving flop could sample a
// wrong intermediate value. Instead pointers are converted to Gray code
// (only ONE bit changes per increment) and passed through 2-flop
// synchronizers. Full is generated in the write domain, empty in the
// read domain, each comparing its local Gray pointer with the synchronized
// pointer from the other domain.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps

module async_fifo #(
    parameter DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 4           // depth = 2**ADDR_WIDTH = 16
) (
    input  wire                  wr_clk,
    input  wire                  wr_rst_n,
    input  wire                  wr_en,
    input  wire [DATA_WIDTH-1:0] wr_data,
    output wire                  full,
    input  wire                  rd_clk,
    input  wire                  rd_rst_n,
    input  wire                  rd_en,
    output reg  [DATA_WIDTH-1:0] rd_data,
    output wire                  empty
);
    localparam DEPTH = 1 << ADDR_WIDTH;

    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    // Pointers have one extra bit: it distinguishes full from empty when
    // the address parts are equal.
    reg [ADDR_WIDTH:0] wr_ptr_bin, wr_ptr_gray;
    reg [ADDR_WIDTH:0] rd_ptr_bin, rd_ptr_gray;

    // Synchronized copies of the opposite domain's Gray pointer
    reg [ADDR_WIDTH:0] rd_gray_sync1, rd_gray_sync2;  // into wr_clk domain
    reg [ADDR_WIDTH:0] wr_gray_sync1, wr_gray_sync2;  // into rd_clk domain

    function [ADDR_WIDTH:0] bin2gray(input [ADDR_WIDTH:0] bin);
        bin2gray = bin ^ (bin >> 1);
    endfunction

    wire wr_accept = wr_en & ~full;
    wire rd_accept = rd_en & ~empty;

    wire [ADDR_WIDTH:0] wr_ptr_bin_next  = wr_ptr_bin + (wr_accept ? 1 : 0);
    wire [ADDR_WIDTH:0] rd_ptr_bin_next  = rd_ptr_bin + (rd_accept ? 1 : 0);
    wire [ADDR_WIDTH:0] wr_ptr_gray_next = bin2gray(wr_ptr_bin_next);
    wire [ADDR_WIDTH:0] rd_ptr_gray_next = bin2gray(rd_ptr_bin_next);

    // Full/empty are registered flags (a combinational flag would create
    // a loop: accept depends on flag, next pointer depends on accept).
    // Full next: next write Gray pointer equals synchronized read Gray
    // pointer with its two MSBs inverted (classic Cummings condition).
    reg full_r, empty_r;
    wire full_next = (wr_ptr_gray_next ==
                   {~rd_gray_sync2[ADDR_WIDTH:ADDR_WIDTH-1],
                     rd_gray_sync2[ADDR_WIDTH-2:0]});
    // Empty next: next read Gray pointer equals synchronized write pointer.
    wire empty_next = (rd_ptr_gray_next == wr_gray_sync2);
    assign full  = full_r;
    assign empty = empty_r;

    // Write domain
    always @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) begin
            wr_ptr_bin  <= 0;
            wr_ptr_gray <= 0;
            rd_gray_sync1 <= 0;
            rd_gray_sync2 <= 0;
            full_r <= 0;
        end else begin
            full_r <= full_next;
            wr_ptr_bin  <= wr_ptr_bin_next;
            wr_ptr_gray <= wr_ptr_gray_next;
            rd_gray_sync1 <= rd_ptr_gray;      // 2-flop synchronizer
            rd_gray_sync2 <= rd_gray_sync1;
            if (wr_accept)
                mem[wr_ptr_bin[ADDR_WIDTH-1:0]] <= wr_data;
        end
    end

    // Read domain (registered read data)
    always @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) begin
            rd_ptr_bin  <= 0;
            rd_ptr_gray <= 0;
            wr_gray_sync1 <= 0;
            wr_gray_sync2 <= 0;
            empty_r <= 1;
            rd_data <= {DATA_WIDTH{1'b0}};
        end else begin
            empty_r <= empty_next;
            rd_ptr_bin  <= rd_ptr_bin_next;
            rd_ptr_gray <= rd_ptr_gray_next;
            wr_gray_sync1 <= wr_ptr_gray;      // 2-flop synchronizer
            wr_gray_sync2 <= wr_gray_sync1;
            if (rd_accept)
                rd_data <= mem[rd_ptr_bin[ADDR_WIDTH-1:0]];
        end
    end

endmodule
