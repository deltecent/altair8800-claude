# WordMaster — Project Notes

## Goal

A byte-exact disassembly of **WordMaster 5.55A** (MicroPro, 1978), the CP/M
screen editor, recovered from `WM.COM`. `WM.ASM` reassembles under CP/M
`ASM` + `LOAD` to a file identical to the original `WM.COM` (10496 bytes).

The disassembly is generated, not hand-written: a control-flow trace
(`trace.py`) separates code from data, an annotation map (`wm_map.py`) supplies
seeds / labels / region overrides, and `disasm.py` emits the `.ASM`.

## Source files

| File | Purpose |
|------|---------|
| `WM.COM` | the original binary being disassembled (ground truth) |
| `WM.HLP` | WordMaster help file (shipped data) |
| `disasm.py` | 8080 disassembler/annotator — emits `WM.ASM` |
| `trace.py` | recursive-descent control-flow trace (code vs data) |
| `wm_map.py` | annotation map: SEEDS, PTR_TABLES, INLINE_CALLS, LABELS, … |
| `build.py` | reassembles `WM.ASM` under CP/M and diffs against `WM.COM` |
| `WM.ASM` | generated disassembly (run `disasm.py` to regenerate) |

## Toolchain

- [x] `ASM` + `LOAD` (single self-contained `.ASM`, `ORG 0100H`)
- [ ] `M80` + `L80`

## Build steps

```text
../../simdrive/run disasm.py     # regenerate WM.ASM from the trace + map
../../simdrive/run build.py      # reassemble under CP/M, verify byte-exact
```

`build.py` assembles under the name `WMT` (so `WM.COM` is never touched),
`W`'s the result back as `WMT.COM`, and diffs. Success prints
`BYTE-EXACT MATCH ✓`.

## Trace status

- code coverage: ~82.7% reachable (rest is data: strings, tables, work area)
- `INLINE_CALLS` handles `1FD0` (BDOS call with an inline function-number byte)
- `25A7..29B8` is the working-variable / buffer area (emitted as `DB`)

## Ready prompt

This disk's CP/M prompt: `A0>`.

## Test status

`build.py` → BYTE-EXACT MATCH ✓
