# RV64IM Single-Issue Processor

This project implements a conservative single-issue, in-order RV64IM
processor. It has one architectural instruction stream and does not implement
superscalar dispatch or retirement.

## Pipeline structure

The processor uses explicit pipeline records:

1. IF/ID holds a fetched instruction and its PC.
2. ID/EX holds decoded operands, the destination register, immediate data,
   and control fields.
3. EX/MEM holds an execute result or memory effective address and control
   fields.
4. MEM/WB holds the value or memory result that may be committed.

Stages advance in program order. A mispredicted branch or jump invalidates
younger fetch and decode state and restarts instruction fetch at the correct
PC.

## Frontend

The frontend fetches 64-byte instruction lines through the 16 KiB instruction
L1 cache. Fetch is serialized: one instruction request is outstanding at a
time, and the next request is issued when the fetched instruction enters
IF/ID. The next fetch PC comes from the IF-stage branch predictor rather than
always being PC + 4.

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

## Decode and execute

The decoder translates RV32 instruction words into codewords. The ALU supports
the RV64I integer operations and RV64M multiply, divide, and remainder
operations used by the project.

Loads and stores use the 64 KiB write-back data L1 cache. Load values are
sign-extended or zero-extended according to the instruction size. Stores are
generated through the data-cache write interface and remain ordered through
memory writeback.

## Control hazards

Branches and jumps are resolved in execute against their IF-stage prediction.
Only mispredictions flush younger pipeline state (IF/ID, ID/EX, and the
in-flight fetch). Forwarding supplies EX/MEM and MEM/WB results to dependent
instructions. A load-use dependency stalls decode until the load is available.

## Memory and AXI

The cache wrappers share a small AXI arbiter:

- Instruction and data reads use eight-beat WRAP bursts.
- Data-cache writebacks use eight-beat INCR bursts.
- The arbiter gives no read/write response before all required beats complete.
- System snoops invalidate matching cache lines.

## Commit and system calls

Register writes occur only from valid MEM/WB entries. The architectural
register file never receives speculative writeback. Stores call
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
make run PROG="mktest/test_perf"
```

### Performance counters

At the end of simulation, the processor prints `==== perf:` lines with
cycles, retired instructions, IPC, branch and JALR mispredict rates, and the
BTB hit rate. To try a different BTB size, change `BTB_ENTRIES` in the `top`
parameter list, or pass `-GBTB_ENTRIES=<n>` to Verilator.

Measured results (no trace; prog2 run with argument `100`). Program output is
identical in every configuration:

| Program | No prediction | BTB 64 + RAS | BTB 256 + RAS |
|---|---|---|---|
| prog1 cycles (IPC) | 701,154 (0.174) | 661,776 (0.184) | 661,776 (0.184) |
| prog2 cycles (IPC) | 740,004 (0.175) | 697,698 (0.186) | 697,332 (0.186) |
| prog3 cycles (IPC) | 3,467,466 (0.204) | 3,156,276 (0.224) | 3,156,276 (0.224) |
| prog4 cycles (IPC) | 101,594,622 (0.227) | 95,915,064 (0.241) | 94,859,610 (0.243) |
| Branch mispredicts (prog1 / prog4) | 28.5% / 45.2% | 11.3% / 26.1% | 11.3% / 15.9% |
| JALR mispredicts (prog1 / prog4) | 100% / 100% | 1.6% / 0.04% | 1.5% / 0.02% |

Gains are bounded by the serialized fetch, which delivers about one
instruction every three cycles.
