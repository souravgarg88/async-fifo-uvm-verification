# Asynchronous FIFO — Design & UVM Verification

An asynchronous FIFO (16 entries × 8 bits) with independent write/read clocks, written in Verilog, verified with a UVM testbench in SystemVerilog.

## Why asynchronous FIFOs are tricky (CDC)

When data crosses between two clock domains, multi-bit binary pointers cannot be sampled directly by the other clock — several bits change at once and the receiving flop may capture a wrong intermediate value (metastability / incoherent sampling). The standard solution, used here:

1. Convert pointers to **Gray code** — only one bit changes per increment.
2. Pass Gray pointers through **2-flop synchronizers** into the opposite domain.
3. Generate **full** in the write domain and **empty** in the read domain by comparing the local Gray pointer with the synchronized one (full uses the classic two-MSB-inverted comparison).
4. Pointers carry **one extra bit** to distinguish full from empty when addresses match.
5. Full/empty are **registered** flags to avoid combinational loops between flag, accept logic, and next-pointer logic.

## Project structure

```
rtl/async_fifo.v    Async FIFO RTL (Verilog, Gray-code CDC)
tb/fifo_if.sv       Dual-clock interface + assertion
tb/fifo_pkg.sv      UVM components: transaction, driver, monitor,
                    sequencer, agent, scoreboard, sequences, env, test
tb/top.sv           100 MHz write clock, ~71 MHz read clock, run_test
sim/Makefile        VCS / Questa / Xcelium run targets
sim/filelist.f      Compile file list
```

## Testbench architecture

```
Sequence ──> Sequencer ──> Driver ──> DUT (async FIFO, 2 clocks)
                                      │
Monitor (write-domain + read-domain processes)
   │
   └──> Scoreboard (queue reference model + corner-case coverage)
```

- **Driver** issues writes on the write clock and reads on the read clock, driving on falling edges to avoid races.
- **Monitor** runs one process per clock domain. It reports accepted writes/reads and flags **overflow attempts** (write while full) and **underflow attempts** (read while empty). Read data is sampled one cycle after an accepted read because the DUT output is registered.
- **Scoreboard** keeps a queue as the reference model — data must come out in exactly the order it went in. Overflow/underflow attempts must be dropped/ignored by the DUT.
- **Sequences**: directed fill-to-full (16 entries) + overflow attempt + drain + underflow attempt, then 300 constrained-random operations.
- **Coverage** tracks operation type and overflow/underflow corner cases.

## How to run

Requires a UVM-capable simulator (VCS, Questa, or Xcelium):

```bash
cd sim
make vcs      # or: make questa / make xrun
```

The scoreboard prints pass/fail read counts, overflow/underflow attempt counts, and coverage at the end.

## What was verified

- Data ordering across asynchronous clocks (100 MHz write vs ~71 MHz read).
- Full condition: filling all 16 entries, extra write correctly dropped.
- Empty condition: draining the FIFO, extra read correctly ignored.
- Constrained-random mixed read/write traffic checked against the queue model.

## Key learning points

- Clock-domain crossing (CDC) fundamentals and metastability.
- Gray-code pointer synchronization with 2-flop synchronizers.
- Full/empty generation in separate clock domains.
- Multi-clock UVM monitoring and queue-based scoreboarding.

## Test plan
Dual-clock testbench (100 MHz write, 71 MHz read) with 300 constrained-random transfers, queue-based scoreboard, full/empty and overflow/underflow checks.

## Verification Features
- Dual-clock environment (100 MHz write / 71 MHz read), queue-based scoreboard
- Directed boundary tests (full, empty, overflow, underflow, simultaneous read/write) + 300 constrained-random transfers
- SVA flag checks, coverage cross of occupancy vs. operation
- CDC safety: Gray-code pointers, 2-flop synchronizers, extra-bit full/empty detection

## Notes
- Write and read sides have separate active-low resets (`wr_rst_n` / `rd_rst_n`), one per clock domain.
