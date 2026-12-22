//-----------------------------------------------------------------------------
// fifo_pkg.sv - UVM testbench for the asynchronous FIFO.
// The driver performs write and read operations on their own clocks.
// The monitor reports accepted writes/reads (and overflow/underflow
// attempts) to the scoreboard, which keeps a queue as reference model:
// data must come out in exactly the order it went in.
//-----------------------------------------------------------------------------
package fifo_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    typedef enum bit {WRITE, READ} fifo_op_e;

    class fifo_transaction extends uvm_sequence_item;
        rand fifo_op_e op;
        rand bit [7:0] data;       // write data (or observed read data)
        bit overflow_attempt;      // wr_en while full   (set by monitor)
        bit underflow_attempt;     // rd_en while empty  (set by monitor)
        constraint c_mix { op dist {WRITE := 55, READ := 45}; }
        `uvm_object_utils_begin(fifo_transaction)
            `uvm_field_enum(fifo_op_e, op, UVM_ALL_ON)
            `uvm_field_int(data, UVM_ALL_ON)
        `uvm_object_utils_end
        function new(string name = "fifo_transaction"); super.new(name); endfunction
    endclass

    // Driver: one operation at a time, driven on the falling edge of the
    // relevant clock so the DUT samples stable signals on the rising edge.
    class fifo_driver extends uvm_driver #(fifo_transaction);
        `uvm_component_utils(fifo_driver)
        virtual fifo_if vif;
        function new(string name, uvm_component parent); super.new(name, parent); endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db#(virtual fifo_if)::get(this, "", "vif", vif))
                `uvm_fatal("NOVIF", "fifo_driver: virtual interface not set")
        endfunction

        task run_phase(uvm_phase phase);
            vif.wr_en <= 0; vif.rd_en <= 0; vif.wr_data <= 0;
            wait (vif.wr_rst_n && vif.rd_rst_n);
            forever begin
                seq_item_port.get_next_item(req);
                if (req.op == WRITE) do_write(req.data);
                else                 do_read();
                seq_item_port.item_done();
            end
        endtask

        task do_write(bit [7:0] data);
            @(negedge vif.wr_clk);
            vif.wr_en <= 1; vif.wr_data <= data;
            @(negedge vif.wr_clk);
            vif.wr_en <= 0;
        endtask

        task do_read();
            @(negedge vif.rd_clk);
            vif.rd_en <= 1;
            @(negedge vif.rd_clk);
            vif.rd_en <= 0;
        endtask
    endclass

    // Monitor: separate processes for the two clock domains.
    // A write is "accepted" when wr_en=1 and full=0 at a wr_clk edge;
    // a read is accepted when rd_en=1 and empty=0 at a rd_clk edge, and
    // rd_data is valid in the following cycle (registered output).
    class fifo_monitor extends uvm_monitor;
        `uvm_component_utils(fifo_monitor)
        virtual fifo_if vif;
        uvm_analysis_port #(fifo_transaction) ap;
        function new(string name, uvm_component parent);
            super.new(name, parent); ap = new("ap", this);
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db#(virtual fifo_if)::get(this, "", "vif", vif))
                `uvm_fatal("NOVIF", "fifo_monitor: virtual interface not set")
        endfunction

        task run_phase(uvm_phase phase);
            fork
                watch_writes();
                watch_reads();
            join
        endtask

        task watch_writes();
            fifo_transaction tr;
            forever begin
                @(posedge vif.wr_clk);
                if (vif.wr_rst_n && vif.wr_en) begin
                    tr = fifo_transaction::type_id::create("tr");
                    tr.op = WRITE; tr.data = vif.wr_data;
                    tr.overflow_attempt = vif.full;   // write dropped if full
                    ap.write(tr);
                end
            end
        endtask

        task watch_reads();
            fifo_transaction tr;
            bit pending_read;
            forever begin
                @(posedge vif.rd_clk);
                if (pending_read) begin
                    // rd_data from the accepted read is now valid
                    tr = fifo_transaction::type_id::create("tr");
                    tr.op = READ; tr.data = vif.rd_data;
                    ap.write(tr);
                    pending_read = 0;
                end
                if (vif.rd_rst_n && vif.rd_en) begin
                    if (vif.empty) begin
                        tr = fifo_transaction::type_id::create("tr");
                        tr.op = READ; tr.underflow_attempt = 1;
                        ap.write(tr);
                    end else begin
                        pending_read = 1;
                    end
                end
            end
        endtask
    endclass

    typedef uvm_sequencer #(fifo_transaction) fifo_sequencer;

    class fifo_agent extends uvm_agent;
        `uvm_component_utils(fifo_agent)
        fifo_driver drv; fifo_monitor mon; fifo_sequencer sqr;
        function new(string name, uvm_component parent); super.new(name, parent); endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            mon = fifo_monitor::type_id::create("mon", this);
            if (get_is_active() == UVM_ACTIVE) begin
                drv = fifo_driver::type_id::create("drv", this);
                sqr = fifo_sequencer::type_id::create("sqr", this);
            end
        endfunction
        function void connect_phase(uvm_phase phase);
            if (get_is_active() == UVM_ACTIVE)
                drv.seq_item_port.connect(sqr.seq_item_export);
        endfunction
    endclass

    // Scoreboard: queue reference model + corner-case coverage.
    class fifo_scoreboard extends uvm_scoreboard;
        `uvm_component_utils(fifo_scoreboard)
        uvm_analysis_imp #(fifo_transaction, fifo_scoreboard) imp;
        bit [7:0] exp_q [$];
        int unsigned pass_cnt, fail_cnt, overflow_cnt, underflow_cnt;

        covergroup fifo_cg with function sample(fifo_transaction tr);
            cp_op: coverpoint tr.op;
            cp_overflow:  coverpoint tr.overflow_attempt  { bins hit = {1}; }
            cp_underflow: coverpoint tr.underflow_attempt { bins hit = {1}; }
        endgroup

        function new(string name, uvm_component parent);
            super.new(name, parent);
            imp = new("imp", this);
            fifo_cg = new();
        endfunction

        function void write(fifo_transaction tr);
            bit [7:0] exp;
            fifo_cg.sample(tr);
            if (tr.op == WRITE) begin
                if (tr.overflow_attempt) overflow_cnt++;   // correctly dropped
                else exp_q.push_back(tr.data);
            end else if (tr.underflow_attempt) begin
                underflow_cnt++;                           // correctly ignored
            end else begin
                if (exp_q.size() == 0) begin
                    fail_cnt++;
                    `uvm_error("SB", "Read data received but model queue empty")
                end else begin
                    exp = exp_q.pop_front();
                    if (tr.data === exp) pass_cnt++;
                    else begin
                        fail_cnt++;
                        `uvm_error("SB", $sformatf("DATA MISMATCH exp=0x%0h got=0x%0h",
                                   exp, tr.data))
                    end
                end
            end
        endfunction

        function void report_phase(uvm_phase phase);
            `uvm_info("SB", $sformatf(
                "Reads passed=%0d failed=%0d overflow_attempts=%0d underflow_attempts=%0d coverage=%0.1f%%",
                pass_cnt, fail_cnt, overflow_cnt, underflow_cnt,
                fifo_cg.get_coverage()), UVM_LOW)
        endfunction
    endclass

    // Directed: fill the FIFO completely (16 entries), try one extra write
    // (overflow), drain it, then try reading from empty (underflow).
    class fifo_directed_seq extends uvm_sequence #(fifo_transaction);
        `uvm_object_utils(fifo_directed_seq)
        function new(string name = "fifo_directed_seq"); super.new(name); endfunction
        task send(fifo_op_e op, bit [7:0] data = 0);
            fifo_transaction tr = fifo_transaction::type_id::create("tr");
            start_item(tr); tr.op = op; tr.data = data; finish_item(tr);
        endtask
        task body();
            for (int i = 0; i < 16; i++) send(WRITE, i[7:0]);
            send(WRITE, 8'hFF);                 // overflow attempt
            for (int i = 0; i < 16; i++) send(READ);
            send(READ);                         // underflow attempt
        endtask
    endclass

    // Constrained-random traffic on both clocks.
    class fifo_random_seq extends uvm_sequence #(fifo_transaction);
        `uvm_object_utils(fifo_random_seq)
        int unsigned num = 300;
        function new(string name = "fifo_random_seq"); super.new(name); endfunction
        task body();
            repeat (num) begin
                req = fifo_transaction::type_id::create("req");
                start_item(req);
                if (!req.randomize()) `uvm_error("SEQ", "randomize failed")
                finish_item(req);
            end
        endtask
    endclass

    class fifo_env extends uvm_env;
        `uvm_component_utils(fifo_env)
        fifo_agent agent; fifo_scoreboard sb;
        function new(string name, uvm_component parent); super.new(name, parent); endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            agent = fifo_agent::type_id::create("agent", this);
            sb    = fifo_scoreboard::type_id::create("sb", this);
        endfunction
        function void connect_phase(uvm_phase phase);
            agent.mon.ap.connect(sb.imp);
        endfunction
    endclass

    class fifo_test extends uvm_test;
        `uvm_component_utils(fifo_test)
        fifo_env env;
        function new(string name, uvm_component parent); super.new(name, parent); endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            env = fifo_env::type_id::create("env", this);
        endfunction
        task run_phase(uvm_phase phase);
            fifo_directed_seq dseq = fifo_directed_seq::type_id::create("dseq");
            fifo_random_seq   rseq = fifo_random_seq::type_id::create("rseq");
            phase.raise_objection(this);
            dseq.start(env.agent.sqr);
            rseq.start(env.agent.sqr);
            // Let in-flight reads/writes settle before ending the test
            #500;
            phase.drop_objection(this);
        endtask
    endclass
endpackage
