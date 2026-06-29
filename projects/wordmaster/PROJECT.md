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
| `WM.HLP` | WordMaster help file (shipped data); the authoritative video/command keymap used to verify the command annotations |
| `disasm.py` | 8080 disassembler/annotator — emits `WM.ASM` |
| `trace.py` | recursive-descent control-flow trace (code vs data) |
| `wm_map.py` | annotation map: SEEDS, PTR_TABLES, INLINE_CALLS, LABELS, … |
| `build.py` | reassembles `WM.ASM` under CP/M and diffs against `WM.COM` |
| `WM.ASM` | generated disassembly (run `disasm.py` to regenerate) |
| `WM.md` | design notes: virtual-buffer, buffer manipulation, disk I/O, rendering |
| `WM.pdf` | rendered PDF of `WM.md` (regenerated on each change) |
| `overlays/` | MicroPro per-terminal screen-driver sources (`*.ASM`, `ORG 180H`) + `ReadMe.txt` |
| `Word-Master Manual.pdf` | the original Word-Master manual (160 pp), from deramp.com |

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

## Readability

- Every labelled routine/variable gets a comment in `WM.ASM`: `disasm.py`
  prints a one-line description above each label (harvested from the inline
  `#` comments on the `LABELS` entries via `wm_map.LABEL_DESCS` — single source
  of truth), and the important routines additionally carry multi-line
  `BLOCK_COMMENTS` write-ups (the one-liner is suppressed when a block exists).
- Every internal (local `Lxxxx`) label also gets a one-line note on what its
  block does, from `wm_map.LOCAL_DESCS` (all 356 covered).
- `disasm.py` renders `MVI A,d8` / `CPI d8` console-character immediates as named
  control-char EQUs (`CR` `LF` `ESC` `TAB` `BS` `BEL` `EOF`(^Z) `DEL`, from
  `wm_map.CHAR_EQUS`) or `'c'` literals; counts/masks and the four entries in
  `FORCE_NUMERIC` stay numeric.  (`SUB` is an 8080 mnemonic, so ^Z is `EOF`.)

## Trace status

- code coverage: ~82.9% reachable (rest is data: strings, tables, work area)
- `INLINE_CALLS` handles `1FD0` (`BDOSFN`) and `1FD9` (`BDOSC`) — both read a
  BDOS function number from an inline byte after the CALL.  Marking `1FD9`
  turned the 7 direct sites' fn bytes (previously mis-decoded as `INR D` /
  `LDAX D` / `NOP`) into clear `DB <fn>` lines; still byte-exact.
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
- **Terminal config** (the per-terminal overlay block, `ORG 180H` — see
  `overlays/*.ASM`): `CLRSCRN` `TCURSOR` `OUTCHR` `PBEGMEM` `HITE` `WID` `EREOL`;
  IMSAI-VIO auto-geometry `SCRINIT` `SCRGEOM` (`F7FFH`/`TERMID`/`SCRGATE`).
  This `WM.COM` is byte-identical to deramp's `WM100.COM` (the ANSI/VT100 build)
- **Gap buffer**: `TXTBUF` `TXTBEG` `GAPBEG` `GAPEND` `TXTEND` `BUFEND`
  plus `BUFBEG` `TXTBAS` `QBEG`/`QEND` (the ^Q scratch buffer) and `DIRFLG`
- **BDOS layer**: `BDOSC` (inline-fn BDOS call; `BDOSFN` is the DMA-80H wrapper)
- **Random-record disk engine**: `SETREC` `RDSEC` `RDNEXT` `RDPREV` `WRSEC`
  `WRREC` `WRRECP` `RECINC` `RECDEC`; sector staging `SECBUF` `STAGSEC` `CLNSEC`
- **Virtual buffering**: `PAGEOUT`/`SPILL` (evict top) `PAGEBOT`/`SPILLB` (evict
  bottom) `FILLBUF` `REWIND` `FLUSHTX` `SAVCLO` `PAGEDIR`; input side `RDIN`
  `INRDY` (+ `BAKRDY` flag)
- **Buffer management**: `PUTHOLE` (gap move) `PUTGAP` `GAPRSV` `MKGAP`;
  right-of-cursor scan `RGET0` `RGET` `RPEEK` `RPEEKX` (mirror of `PEEKL`)
- **FCBs**: `OUTFCB` (new version) `BAKFCB` (`WMBACKUP$$$`) `AUXFCB` (help / ^R/^W)
- **BIOS/console**: `BIOSC` (WBOOT-vector dispatch) `KBDIN` `KBDST` `CONO`
  `OUTCH0` `OUTCHR` `PUTCC` `TRKPOS` `LASTCH` `POLLBRK` `CKBRK`
- **Type-ahead keyboard ring**: producer `GETKEY` / consumer `GETBUF` over the
  ring `KBRING` (`KBHEAD`/`KBTAIL`); `VIDECHO` is the `^V` echo-to-video handler
- **Display tab history**: `CONOUT` keeps `TABHIST`/`TABPTR` (per-line tab
  widths) so `BSCHAR`/`BSCOL`/`CURLEFT` backspace over a tab by the right
  number of columns; line output `PUTDSP`/`ENDLN`/`CLREOLN`/`PUTCOL`
- **Common helpers**: `ERRMSG` (inline-message abort) `IPRINT` (inline string)
  `PEEKLX` `ISWHITE` `SKIPWS` `UPCASE` `OPTSET`/`OPTFLG` `CNTDEC`/`CNTTST`
  `UPDMARK` `MARKCUR` `PUTCERR` `LINEPOP` `GETFNC`
- **Terminal / cursor addressing**: `OUTCH` `CLRHOM` `SETXY` `HOME` `CLS`
  `EREOL` `PADDLY` `GOROW` `GOSAV`
- **Display**: `PUTCUR` (move cursor = slide the gap) and `REFRESH` (repaint
  driver)
- **REFRESH layout/scroll engine**: `VIDEO` (full-screen edit mode) `MEASURE`
  `LAYOUT` `REDRAWQ` `SCRLFIX` `DRWFLAG` `SETRDRW` `RPOLL` `MEASCUR` `SETROW`
  `ROWROOM` `STEPPOS` `FEEDNL` `WAITKEY` `POLLKEY` `SCRINIT`; state vars
  `WINROW` `ROWTMP` `SCRNOK` `CURLOK` `PREVKEY` `REPACC` `TERMID`.  The
  measure-time snapshot vars (`2687`/`2689`/`268B`/`268D`/`2691`/`2693`/`2695`)
  have verified roles documented in the `MEASURE` comment but keep `Lxxxx`
  names to avoid over-precision.
- **Command interpreter**: `CMDISP` `CGETC` `CGETU` `CMDINI` `CLRCNT` `CNUM`
  `ISDIGIT`; state `CMDPTR` `CMDCNT`
- **Find / substitute engine**: `FIND` `FINDA` `SUBS` `SUBSA` (the F/N/R/S
  commands) over `FINDB`/`SUBB`; matchers `MATCHF` `MATCHB`, scanners `SCANF`
  `SCANB` `NLFWD` `NLBACK`, wildcard `WCMATCH` (^A any / ^S separator / ^O
  not-X), `ISALNUM`; movement `GOLINE` `CHRPOS`; string parse `RDSTR`/`RDSTR2`
  into `SRCHBUF`/`SRCHLEN`
- **Video-mode edit commands**: the `KEY*` handlers' functions are documented
  in the `VKTAB` block comment (full keymap from `WM.HLP`).  Shared primitives
  named: `DELL` `DELR` `DELTO` `DELLN` `INSCRLF` `MVPREP` `ROWUP` `ROWDN`
  `GETREP` `ISREP` `TOCOL` `TOROW`
- **More command handlers**: `APPEND` `CMDINS` `CMDLOOP` `QBUFOP` `SLEEP`
  `PUTCHR`; edit-exit `ENDEDIT` `ASKABRT` `EDNEXT` `EDEND` `EDORIG` `EDQUIT`
- **Startup / main loop**: `INIT` (entry, version check, buffer + FCB setup,
  paging-constant computation, file open) → `CMDLP` (top-level loop) with
  `RDLINE`; flags `DBGFLG` `DSTDRV` `NEWFIL`; paging constants `BUFLO` `BUFHI`
  `IOBATCH` (the rest of the `272B`..`2730` cluster described in the `INIT`
  comment)
- **Q-buffer operations**: `QBUFOP` dispatch over `QPUT` `QGET` `QLOAD` `QTYPE`
  `QKILL` `QEXEC` (macro) with `QCLRNEW` `QCOPY` `QROOM` `CKSTACK`; the
  Q-buffer is a second gap buffer (`QBEG`/`QEND`) sharing the text's insert
  helpers `INSBLK` `INSSTR` `CPYGAP`
- **Block file I/O**: `YANKF` (Y) `WRITEF` (W) over `AUXFCB`, with `GETFCB`
  (parse filename) and `WRBLK`
- **Edit-finish / .BAK rename**: `ENDEDIT` (save dance: `SAVCLO`, rename
  original→`.BAK`, rename `OUTFCB`→original) via `RENAME`; file cleanup
  `CLOSEC`/`CLSBAK`/`KILLBAK`/`DELRST`/`ZERORR`
- **Scroll-step paging layer**: `SCRLST` `MKROOM` `PAGEWIN` `PGNEED` (+ margin
  `PGMARGN`) — ties cursor movement / whole-file search to disk paging
- **MEASURE snapshot vars**: `BOTROWS` `WINBOT` `WINAFT` `LINTOP` `CURSPOS`
  `MCROW`/`MCROWP` (roles in the `MEASURE` comment)
- **16-bit / memory library**: `POPRET` (the universal PUSH-B/D/H epilogue),
  `MEMCPY`/`MEMCPYR` `CKCOPY` `NEGHL`/`NEGBC` `SUBHD`/`SUBDH` `SPANBC`
  `SUBCLP`/`SUBCLP2` `LDPAIR`/`LDPAIR2`; pointer-array mechanics `PRSPAN`
  `AFTLEN` `BUFSUM` `NEXTPR` `HOLEUP`/`HOLEDN`; `BAKEXT`/`CPYBAK`/`CPYTYP`
- **Residual flags / record marks**: `SCRGATE` `LPONCE`; disk record marks
  `OUTREC` `SRCREC` `BAKREC`; scratch paging counts `PGSCALE` `PGSCAL2`.
  `269D`/`26A4`/`26A6` are vestigial (always 0 — noted at `L269D`)

The virtual-buffer model (window of the file in RAM, spilled to / re-read from
`OUTFCB`, filled from the source/backup files) is written up in the `PAGEOUT`
block comment in `wm_map.py`.

Every subroutine (every CALL target) is now named and carries at least a
one-line description; the important ones also have multi-line block comments.
What remains as `Lxxxx` is intentional and by choice: the 356 purely-local
jump targets (loop tops / branch joins) inside already-named, already-commented
routines — these keep `L<addr>` so the address stays visible for cross-
referencing the binary, but each now carries a one-line note (`LOCAL_DESCS`)
on what its block does.  A few data cells also stay `Lxxxx`: the vestigial
flags `269D`/`26A4`/`26A6` (always 0 — noted at `L269D`), `272C` (write-only
constant), `26CD` (an FCB-adjacent record base, role unconfirmed), and the
register-snapshot temporaries in MEASURE.

## Ready prompt

This disk's CP/M prompt: `A0>`.

## Test status

`build.py` → BYTE-EXACT MATCH ✓
