// FIFO interface with two independent clocks (write domain / read domain).
interface fifo_if (input logic wr_clk, input logic rd_clk);
    logic       wr_rst_n, rd_rst_n;
    logic       wr_en, rd_en;
    logic [7:0] wr_data, rd_data;
    logic       full, empty;

    // SVA: full and empty must never be high at the same time.
    property p_not_full_and_empty;
        @(posedge wr_clk) disable iff (!wr_rst_n) !(full && empty);
    endproperty
    a_not_full_and_empty: assert property (p_not_full_and_empty)
        else $error("FIFO: full and empty both high");
endinterface
