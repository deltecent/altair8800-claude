# WordMaster — Project Notes

## Goal

A byte-exact disassembly of **WordMaster 5.55A** (MicroPro, 1978), the CP/M
screen editor, recovered from `WM.COM`. `WM.ASM` reassembles under CP/M
`ASM` + `LOAD` to a file identical to the original `WM.COM` (10496 bytes).

The disassembly is generated, not hand-written: a control-flow trace
(`trace.py`) separates code from data, an annotation map (`wm_map.py`) supplies
seeds / labels / region overrides, and `disasm.py` emits the `.ASM`.

## Methodology — from `WM.COM` to commented source

The disassembly was produced by a *reproducible pipeline*, not by hand-editing a
listing.  Nothing in the human-readable output (labels, comments, EQU names) is
allowed to change a single emitted byte — the byte-exact reassembly is the proof
that the code/data split and every operand is correct.  The steps:

1. **Ground truth.**  `WM.COM` (10496 bytes, `ORG 0100H`) is the only input.
   Every other artifact is derived from it and must reassemble back to it.

2. **Code/data separation (`trace.py`).**  A recursive-descent control-flow
   trace starts at the program entry and walks every `CALL` / `JMP` /
   conditional branch, marking reached bytes as *code*.  What is never reached
   is *data* (strings, tables, the work area, the text buffer).  This alone
   reaches ~82.9%; the trace cannot follow computed jumps or pointer tables, so
   the rest is supplied by the map.

3. **Annotation map (`wm_map.py`)** — the hand-maintained knowledge, kept
   separate from the engine so the engine stays generic:
   - `SEEDS` — extra code entry points the trace can't discover (dispatch
     targets reached through pointer tables / computed jumps).
   - `REGIONS` — explicit code/data overrides where the trace guesses wrong.
   - `PTR_TABLES` — address tables to emit as `DW` and to seed as code targets.
   - `INLINE_CALLS` — `CALL`s that consume an inline argument byte after the
     call (e.g. `BDOSFN`/`BDOSC` read a BDOS function number), so the byte is
     emitted as `DB <fn>` instead of being mis-decoded as the next instruction.
   - `LABELS` / `LABEL_DESCS` / `LOCAL_DESCS` — names and one-line descriptions.
   - `BLOCK_COMMENTS` / `LINE_COMMENTS` — multi-line write-ups and inline notes.
   - `CHAR_EQUS` / `FORCE_NUMERIC` — render console immediates as named control
     chars (`CR`/`LF`/`ESC`/…) or `'c'` literals, except where they're counts.

4. **Emit (`disasm.py`).**  An 8080 disassembler walks the image using the trace
   + map: code regions become mnemonics with absolute addressing, data regions
   become `DB`/`DW` lines (with an ASCII gutter), referenced addresses become
   labels, and the harvested descriptions/comments are attached above each
   label.  Output is `WMT.ASM`.

5. **Verify (`build.py`).**  Reassemble under CP/M `ASM` + `LOAD` and diff
   against `WM.COM`.  Byte-exact is the invariant: any wrong code/data boundary,
   operand, or `DB` value changes a byte and fails the build.  This is what lets
   the map be edited freely and trusted.

6. **Recover meaning (the iterative part).**  Names and comments come from
   *access-site analysis* — for each address, find every instruction that reads
   or writes it and infer the role from how it's used — cross-referenced against
   external evidence: `WM.HLP` (the authoritative command/keymap), the
   *Word-Master Manual*, and the per-terminal overlay sources in `overlays/`
   (which share labels with the main image).  Each newly understood routine adds
   a `LABELS`/`*_DESCS`/`BLOCK_COMMENTS` entry, the pipeline is re-run, and the
   byte-exact check confirms nothing was disturbed.  Iterating this loop is how
   the raw bytes became the fully-labelled, fully-commented source; the current
   coverage (every CALL target named and described) is summarized under
   **Annotation status** below.

## Source files

| File | Purpose |
|------|---------|
| `src/WM.COM` | the original binary being disassembled (ground truth — an input, not a build output) |
| `WM.HLP` | WordMaster help file (shipped data); the authoritative video/command keymap used to verify the command annotations |
| `disasm.py` | 8080 disassembler/annotator — reads `src/WM.COM`, emits `WMT.ASM` (LF working copy) |
| `trace.py` | recursive-descent control-flow trace (code vs data) |
| `wm_map.py` | annotation map: SEEDS, PTR_TABLES, INLINE_CALLS, LABELS, … |
| `build.py` | writes canonical `src/WM.ASM`/`src/WM.PRN`, reassembles under CP/M, diffs against `src/WM.COM` |
| `WMT.ASM` | working disassembly source (LF, gitignored); `disasm.py` output |
| `src/WM.ASM` | canonical disassembly (CRLF, committed); `build.py` output — kept in sync with `src/WM.PRN` |
| `src/WM.PRN` | CP/M `ASM` listing of `src/WM.ASM` (committed); `build.py` `W`'s it back from the disk and mirrors it into `src/` |
| `WM.md` | design notes: virtual-buffer, buffer manipulation, disk I/O, rendering |
| `WM.pdf` | rendered PDF of `WM.md` (regenerated on each change) |
| `overlays/` | MicroPro per-terminal screen-driver sources (`*.ASM`, `ORG 180H`) + `ReadMe.txt` |
| `Word-Master Manual.pdf` | the original Word-Master manual (160 pp), from deramp.com |

## Toolchain

- [x] `ASM` + `LOAD` (single self-contained `.ASM`, `ORG 0100H`)
- [ ] `M80` + `L80`

## How the SIMH altair8800 simulator is used

Yes — the simulator is the execution substrate for the whole verify step.  The
assembly is never built with a host-side reimplementation; it is built by the
*real* CP/M `ASM` + `LOAD`, running on the *real* SIMH `altair8800` 8080
simulator.  That is what makes "byte-exact" meaningful: the same toolchain that
produced the original `WM.COM` is what reproduces it.

- **Driver.**  `build.py` drives the sim through the shared `simdrive` driver
  (`../../simdrive/simdrive.py`), run via `../../simdrive/run` (the bundled venv
  with `simdrive` importable and `cwd` set to this project).  `simdrive` spawns
  the actual `altair8800` binary under a pty (via `pexpect`), boots CP/M, and
  types at the console — no DSK-image surgery.
- **Boot config (`altair8800.ini`).**  `set throttle 50K/1` (keep host CPU sane
  at the prompt), `attach dsk0 CPM22-8MB-56K-SIM.DSK` (MITS 88-DCDD controller,
  the 8 MB serial-drive CP/M image), `boot dsk0`.  Its `A0>` prompt is what the
  driver waits on.
- **File transfer.**  `simdrive` uses CP/M's **R** (host→guest) and **W**
  (guest→host) utilities to move files across the boundary: `R src/WM.ASM` reads
  the host source onto the disk (R strips the directory, so it lands as `WM.ASM`);
  `W WM.PRN T` / `W WMT.COM` copy the listing and the built binary back out.  Host
  source is CRLF-normalized on the way in (CP/M `ASM` loops forever on LF-only
  files).
- **What runs in the sim vs. on the host.**  `trace.py`, `wm_map.py`, and
  `disasm.py` are pure host Python and never touch the simulator — they only
  read `src/WM.COM`'s bytes and emit text.  The simulator is used *only* by
  `build.py`, and *only* to assemble (`ASM WM` / `LOAD WM`) and verify.

See `../../SIMULATOR.md` for the full driver API, file-transfer rules, and the
console-debugging commands (`^E` / breakpoints / `S` / `N` / `REG` / `M`).

## Build steps

```text
../../simdrive/run disasm.py     # regenerate WMT.ASM (LF working copy) from trace + map
../../simdrive/run build.py      # write CRLF src/WM.ASM + src/WM.PRN, reassemble, verify byte-exact
```

`disasm.py` writes `WMT.ASM` (LF, gitignored).  `build.py` reads it, writes the
canonical CRLF `src/WM.ASM` to the host, `R`'s it onto the disk, assembles
`ASM WM` + `LOAD WM`, and `W`'s the listing back as `WM.PRN`, which it moves into
`src/`.  The built binary is renamed to `WMT.COM` on the disk before being `W`'d
back (so the ground-truth `src/WM.COM` is never touched) and diffed; success
prints `BYTE-EXACT MATCH ✓`.  `src/WM.ASM` and `src/WM.PRN` are produced in the
same run from the same source, so they are always committed together and in sync.

Build artifacts are tracked in `src/` here as in the other projects, with one
exception worth stating: `src/WM.COM` is the *input* to the disassembly, not an
output, and this project has no `.SYM` at all — CP/M `ASM` emits no symbol table
(only M80/L80 projects such as `notepad` and `viedit` produce one).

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
