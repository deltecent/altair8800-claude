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

- code coverage: ~82.9% reachable (rest is data: strings, tables, work area)
- `INLINE_CALLS` handles `1FD0` (BDOS call with an inline function-number byte)
- `25A7..29B8` is the working-variable / buffer area (emitted as `DB`)
- `29D5` (`TXTBUF`) is the text-buffer start, not code; rest of file = sector tail

## Annotation status

Named so far (all in `wm_map.py`, verified by access-site analysis):

- **I/O & helpers**: `CONOUT` `CRLF` `PUTSTR` `DECOUT` `GETKEY` `COLADV`
  `LDHLI` `ADDAHL` `CMP16` `PEEKL`
- **Error/abort**: `BDOSFN` `FATAL` `ABORT` `SAVSP` `BRKFLG`
- **File ops**: `OPENF` `CLOSEF` `DELF` `MAKEF` `RENF`
- **Key dispatch**: `KEYDISP` `CURKEY` `INSCHR` `RUBOUT` + `VKTAB` (`KEYA`..`KEYZ`,
  `KEYESC`/`KEYFS`/`KEYRS`)
- **Screen state** (`2680` block): `TXTROWS` `CURROW` `OLDROW` `SAVROW` `CURCOL`
  `GOALCOL` `DSPADJ` `REDRAW` `INSMOD`
- **Terminal config**: `SCRNHT` `SCRNWID` `CLREOL` `BUFBASE`
- **Gap buffer**: `TXTBUF` `TXTBEG` `GAPBEG` `GAPEND` `TXTEND` `BUFEND`

Not yet named (need deeper, slower routine-level tracing; left as `Lxxxx` to
avoid mislabeling): the cursor save/restore snapshot group (`2689`/`268B`/
`268D`/`2691`/`2693`/`2695`), the char-display state machine (`26A0`/`26A2`/
`26A4`), `2685` (a row/scroll accumulator with conflicting uses), and most
buffer-operation routines (inlined gap shuffles).

## Ready prompt

This disk's CP/M prompt: `A0>`.

## Test status

`build.py` → BYTE-EXACT MATCH ✓
