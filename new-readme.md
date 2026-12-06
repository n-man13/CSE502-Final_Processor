# Two-Wide In-Order RV64IMA Processor

This project implements a conservative two-wide, in-order RV64IMA processor.
The older instruction is lane 0; lane 1 may issue only with an independent,
supported integer operation. RAW/WAW conflicts and unsupported instruction
classes fall back to one instruction at a time. Execution and retirement
remain in program order; there is no register renaming, reorder buffer, or
out-of-order issue.

## Pipeline structure

Each pipeline stage carries up to two ordered instruction records:

1. IF/ID holds up to two fetched instructions and their PCs.
2. ID/EX holds each lane's decoded operands, destination register, immediate,
   and control fields.
3. EX/MEM carries both results; lane 0 alone may perform a data-memory
   operation.
4. MEM/WB commits valid results in lane order, with up to two register writes.

Stages advance in program order. A mispredicted branch or jump invalidates all
younger fetch and decode state, including lane 1, and restarts instruction
fetch at the correct PC.

## Frontend

The frontend fetches 64-byte instruction lines through the 16 KiB instruction
L1 cache. It permits one cache request at a time; an aligned 64-bit response
can supply two adjacent 32-bit instructions. If lane 1 cannot pair, it is
retained for the next issue opportunity. An instruction at the upper half of
a 64-bit beat is issued alone. The next fetch PC comes from the IF-stage
branch predictor rather than always being PC + 4.

## Decode and execute

The decoder translates RV32 instruction words into codewords. Two read-port
pairs, simple integer ALUs, and ordered writeback support two-wide pairing.
The current pairing set is base integer ALU/logical and immediate operations,
including word variants, LUI, and AUIPC. A pair is rejected if the younger
instruction reads the older destination or both instructions write the same
nonzero destination.

RV64M operations remain supported but issue alone. Loads, stores, branches,
jumps, atomics, ECALL, fences, and CSR instructions also issue alone; the
single data-cache port and control-flow recovery remain ordered. Loads and
stores use the 64 KiB write-back data L1 cache. Load values are sign-extended
or zero-extended according to the instruction size.

## Branch prediction

Prediction happens in IF, so a correctly predicted taken branch or jump costs
no flush.

- **Partial decode.** The fetched word is partially decoded to find JAL,
  conditional branches, and JALR, and to compute the PC-relative JAL and branch
  targets.
- **Branch target buffer (BTB).** A direct-mapped, tagged BTB
  (`BTB_ENTRIES`, default 64) is read with the fetch request PC, and the result
  travels with the fetched word. Each entry stores a target and a 2-bit
  saturating counter.
- **Return address stack (RAS).** A circular stack (`RAS_DEPTH`, default 16).
  Calls (`jal`/`jalr` writing x1 or x5) push PC + 4; returns
  (`jalr x0, 0(x1/x5)`) pop.

Prediction rules:

| Instruction | Prediction |
|---|---|
| JAL | Always taken, to PC + offset |
| Conditional branch | BTB counter on a hit; otherwise backward taken, forward not taken |
| Return | Taken, to the top of the RAS (falls back to the BTB if the RAS is empty) |
| Other JALR | Taken, to the BTB target on a hit; otherwise not taken |

The predicted direction and target travel down the pipeline with the
instruction. Execute computes the actual outcome and redirects only when the
direction or the target differs. The BTB is updated once per resolved branch
or JALR. A branch that misses the BTB is allocated only when taken; a JALR
always writes its target. RAS pushes and pops on a wrong path are not
repaired; execute verifies every target, so this affects only accuracy, never
correctness.

## Control hazards

Branches and jumps are resolved in execute against their IF-stage prediction.
Only mispredictions flush younger pipeline state (IF/ID, ID/EX, and the
in-flight fetch). Forwarding supplies both lanes' EX/MEM and MEM/WB results to
dependent instructions. RAW pairs are serialized, and load-use dependencies
stall until the load result is available.

## Memory and AXI

The cache wrappers share a small AXI arbiter:

- Instruction and data reads use eight-beat WRAP bursts.
- Data-cache writebacks use eight-beat INCR bursts.
- The arbiter gives no read/write response before all required beats complete.
- System snoops invalidate matching cache lines.

## Commit and system calls

Register writes occur only from valid MEM/WB entries, in lane order. The
architectural register file never receives speculative writeback. Stores call
`do_pending_write` when accepted and `do_finish_write` after memory completion.
Committed ECALL instructions call `do_ecall` with register arguments and write
the returned value to register x10 where applicable.

## Verification

Build and test with the professor environment:

```bash
make
make run 'PROG=$(CSE502)/tests/project/prog1'
make run PROG="/opt/shared/cse502/tests/wp1/prog1"
cd mktest && make perf
make run PROG="../mktest/test_perf"
make run PROG="../mktest/test_superscalar"
```

`mktest/test_superscalar` checks independent dual retirement, RAW/WAW
serialization, load-to-store and load-to-branch interlocks, ordered LR/SC/AMO
operations, and wrong-path flushing after a taken branch.

### Performance counters

At the end of simulation, the processor prints `==== perf:` lines with
cycles, retired instructions, IPC, branch and JALR mispredict rates, and the
BTB hit rate. To try a different BTB size, change `BTB_ENTRIES` in the `top`
parameter list, or pass `-GBTB_ENTRIES=<n>` to Verilator.

Cycle and IPC measurements (no waveform tracing; `prog2` run with argument
`100`). The first three columns are the historical single-issue predictor
runs; the final two columns are the current two-wide implementation with a
64-entry or 256-entry BTB, both with RAS enabled.

| Program | No prediction (single-issue) | BTB 64 + RAS (single-issue) | BTB 256 + RAS (single-issue) | Two-wide, BTB 64 + RAS | Two-wide, BTB 256 + RAS |
| --- | --- | --- | --- | --- | --- |
| prog1 cycles (IPC) | 701,154 (0.174) | 661,776 (0.184) | 661,776 (0.184) | 485,082 (0.251) | 485,154 (0.251) |
| prog2 cycles (IPC) | 740,004 (0.175) | 697,698 (0.186) | 697,332 (0.186) | 509,292 (0.254) | 508,902 (0.255) |
| prog3 cycles (IPC) | 3,467,466 (0.204) | 3,156,276 (0.224) | 3,156,276 (0.224) | 2,051,931 (0.345) | 2,051,877 (0.345) |
| prog4 cycles (IPC) | 101,594,622 (0.227) | 95,915,064 (0.241) | 94,859,610 (0.243) | 62,207,373 (0.371) | 60,905,289 (0.379) |
| Branch mispredicts (prog1 / prog4) | 28.5% / 45.2% | 11.3% / 26.1% | 11.3% / 15.9% | 11.34% / 26.08% | 11.29% / 15.94% |
| JALR mispredicts (prog1 / prog4) | 100% / 100% | 1.6% / 0.04% | 1.5% / 0.02% | 1.71% / 0.05% | 1.61% / 0.02% |
