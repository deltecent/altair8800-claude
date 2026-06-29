# Inside WordMaster 5.55A

How WordMaster (MicroPro, 1978) actually works, recovered from the byte-exact
disassembly in `WM.ASM`.  This note focuses on the four subsystems that make it
tick: **virtual-buffer management**, **buffer manipulation**, **disk I/O**, and
**screen rendering**.  Routine and variable names below are the ones used in
`WM.ASM`; every snippet is copied from the annotated source.

WordMaster is a ~10 KB `.COM` program that edits files **larger than the
available RAM**.  It does this with a single in-memory **gap buffer** that holds
a *window* onto the file; the rest of the file lives on disk and is paged in and
out as the cursor moves.  Everything else — the screen, the command language,
the Q-buffer — is built on top of that one idea.

A note on portability: WordMaster issues **no `IN`/`OUT` instructions at all**.
All I/O goes through CP/M's BDOS (files) and BIOS (console), so the same binary
runs on any CP/M machine.  The only fixed absolute address it touches outside
its own image is `F7FFH`, a host-supplied screen-geometry byte read at startup.

---

## 1. The data model: one gap buffer, a movable window

The text buffer occupies all RAM from `TXTBUF` (set at install via `PBEGMEM`)
up to `BUFEND` (the top of the TPA, computed at startup).  Within it WordMaster
keeps a classic **gap buffer**: the text is stored in two runs with a hole (the
"gap") between them, and the gap sits exactly at the cursor.

```
 TXTBUF                                                            BUFEND
   |  QBEG..QEND    | TXTBEG ....... GAPBEG [   gap   ] GAPEND ....... TXTEND | free |
   | (Q-buffer)     |  text before cursor   ^cursor    text after cursor      |      |
```

| Pointer | Meaning |
|---------|---------|
| `TXTBEG` | first byte of buffered text (the window's start) |
| `GAPBEG` | the cursor / insertion point; text before it sits below |
| `GAPEND` | first text byte after the cursor |
| `TXTEND` | end of buffered text (the window's end) |
| `BUFEND` | top of usable RAM |
| `QBEG`/`QEND` | a *second* gap buffer — the `^Q` scratch / macro register |

Inserting a character costs one byte off the gap at `GAPBEG`; deleting one
grows the gap.  Moving the cursor one position shuffles a single character
across the gap.  Because `TXTBEG..TXTEND` is only a *window*, the text above
`TXTBEG` and below `TXTEND` is on disk — that is what makes the buffer virtual.

These pointers are actually one row of `(base, limit)` pairs starting at
`BUFBEG`, which lets the same arithmetic walk the Q-buffer, the text, and the
gap uniformly:

```
BUFBEG  QBEG  QEND   ...   TXTBAS  TXTBEG  GAPBEG  GAPEND  TXTEND  BUFEND
```

`PRSPAN` returns the span of one pair, `NEXTPR` steps to the next, and `BUFSUM`
sums every span to get the total bytes in use — the basis of all the
free-space calculations.

---

## 2. Buffer manipulation: moving the gap, inserting, deleting

### Moving the cursor = moving the gap (`PUTCUR`)

`PUTCUR` moves the edit cursor to an arbitrary buffer address `DE` by sliding
the gap there.  It range-checks the target, then slides the gap left or right:

```asm
PUTCUR:
	PUSH	B
	PUSH	D
	PUSH	H
	XCHG
	LHLD	TXTBEG
	CALL	CMP16
	CC	PUTCERR        ; target < TXTBEG  -> 'PUTCUR ERR'
	LHLD	TXTEND
	INX	H
	CALL	CMP16
	CNC	PUTCERR        ; target > TXTEND  -> 'PUTCUR ERR'
	LHLD	GAPBEG
	INX	H
	CALL	CMP16
	JNC	PUTCRT         ; target after the gap -> slide right
	XCHG
	LXI	D,TXTBEG
	JMP	GAPLF          ; slide the gap LEFT (cursor moved up/left)
```

The two slides are the primitives `GAPRT` (right: copy after-gap text *down*
over the gap with `MEMCPY`) and `GAPLF` (left: copy before-gap text *up* with
the reverse copy `MEMCPYR`).  Each rewrites the boundary pointers afterward so
`GAPBEG`/`GAPEND` straddle the new position.  The general "move the gap to
address `DE`" routine is `PUTHOLE`, which chains region slides
(`HOLEUP`/`HOLEDN`) so the Q-buffer and text shift correctly.

### Inserting

`PUTGAP` is the low-level insert: ensure a free byte (`GAPRSV`), store the
character at the gap, advance `GAPBEG`, and update the disk record marks:

```
PUTGAP  ->  GAPRSV (need a free gap byte?)
              gap empty?  ->  MKGAP  (relocate text / page out to make room)
            store char at [GAPBEG], GAPBEG++, UPDMARK
```

Block inserts (paste, file read, search-and-replace) go through `INSBLK` /
`INSSTR`, which loop over chunks calling `MKGAP` then `CPYGAP` (copy bytes into
the gap, masking the high bit).

### Making room — and the virtual-buffer hook

When the gap is exhausted, `MKGAP` is where the in-RAM model meets the disk:

```asm
MKGAP:
	PUSH	B
	PUSH	D
	PUSH	H
MKGAPL:
	CALL	PRSPAN         ; is there already gap room?
	MOV	A,B
	ORA	A
	JNZ	POPRET         ;   yes -> done
	CALL	BUFSUM         ; total bytes in use
	MOV	A,D
	ORA	A
	JNZ	MOVGAP         ; can relocate text within RAM? do it (PUTHOLE)
	CALL	MKROOM         ; else PAGE TEXT OUT TO DISK to free RAM
	JNC	MKGAPL         ; got room -> retry
	CALL	ERRMSG
	DB	'MEM FULL',0H  ; truly out of memory
```

So an ordinary keystroke can, transparently, trigger a disk write.

And because each exhausted gap is refilled by evicting *another* window edge, an
insert is **never bounded by RAM**: paste, read in a file, or run a global
replace that grows the text far past memory and it simply streams out to disk a
sector at a time (`PAGEOUT` to `OUTFCB`, or `PAGEBOT` to `WMBACKUP$$$`).  The
only hard stop is `'MEM FULL'`, which `MKROOM` raises in the degenerate case
where there is no text left *outside* the gap to evict — not because a file is
large.

### Deleting

Deletes simply swallow text into the gap.  `DELTO` removes everything between
the cursor and address `HL` by extending `GAPBEG` backward or `GAPEND` forward;
`DELL`/`DELR` are the single-character left/right cases, and `DELLN` =
`GOLINE` + `DELTO` deletes whole lines.

Deleting is the **mirror of inserting, and cheaper**.  Swallowing text *grows*
the gap, which *frees* RAM — so a delete never has to page anything *out*.  To
remove a span that runs past the in-RAM window, `GOLINE` first pages it *in* a
window at a time (`FILLBUF` forward, `REWIND` backward) so the gap can reach it;
the swallowed bytes are then just discarded — **never written to `OUTFCB`** —
while the input read-marks step past them.  So deleting a 50 KB block reads it
once and throws it away: the work that would have copied it to the output file
simply never happens.  When the file is finally saved, `FLUSHTX` collapses the
gap and emits only the surviving text, so the deleted span never reaches disk at
all.

---

## 3. Virtual-buffer management: paging the window in and out

The editing window is a few-KB slice of the file held in RAM; the rest lives on
disk on two sides — the **output side** to the left of the cursor and the
**input side** to the right:

```
   OUTFCB (output side)  │  RAM window: text + gap  │  source + WMBACKUP$$$ (input side)
     left of the cursor  │     where editing happens │     right of the cursor
```

As the cursor moves, sectors are **read in** at the edge it approaches and
**evicted out** at the edge it leaves, so the window slides along the document.
Four routines do the moving — two bring a sector *into* the window, two push one
*out*:

|                              | reads a sector *in*                | evicts a sector *out*               |
|------------------------------|------------------------------------|-------------------------------------|
| **top edge** (`TXTBEG`)      | `REWIND` (from `OUTFCB`)           | `PAGEOUT` → `OUTFCB` (batch `SPILL`) |
| **bottom edge** (`TXTEND`)   | `FILLBUF` / `RDIN` (from input)    | `PAGEBOT` → input side (batch `SPILLB`) |

So a forward scroll is `PAGEOUT` (evict the top) + `FILLBUF` (read the bottom); a
backward scroll is `REWIND` (read the top) + `PAGEBOT` (evict the bottom).
Higher-level helpers sit on top: `PAGEDIR` reads in whichever way you're
scrolling, `MKROOM` frees gap space by evicting an edge, `PAGEWIN`/`PGNEED` keep
`PGMARGN` of text buffered around the cursor for a search, and `FLUSHTX` /
`SAVCLO` drain everything to `OUTFCB` at save.

Every transfer is one 128-byte record, addressed by an absolute record number the
`SETREC` engine turns into a CP/M extent + record (Section 4) — which is what
lets the window slide either way over a file far bigger than RAM.

### Why a mid-file edit is cheap

Inserting or deleting in the middle of a long file would naively mean shifting
every byte after the edit.  WordMaster never does that — there is no
edit-in-place operation on any disk file.  Editing is a forward **copy** of the
original into a fresh output file, and the edit only ever disturbs the small RAM
window in between.

**The local change** is a gap-buffer operation in RAM (`PUTGAP` to insert,
`DELTO` to delete): move the gap to the cursor, then consume or grow it.
Nothing on disk moves.

**No renumbering.**  When the edited region later scrolls off the top, `PAGEOUT`
*appends* it to `OUTFCB`.  Adding one byte or deleting fifty just changes how
many bytes are appended — the output is written sequentially, so it has no
"middle" to shift.  The input and output sides keep *independent* record
counters, so a size change in the document is never propagated anywhere; the two
streams aren't aligned to each other.

**Concretely**, type a word in the middle of a 100 KB file: the gap absorbs it in
RAM; if the gap is full a few KB of *neighbouring* text spill to disk to make
room — never the 90 KB beyond the edit.  The cost is a handful of 128-byte
transfers, independent of file size or where in the file you are.

What this leaves open is how an edit *survives* scrolling away and back before you
save — the job of the two scratch files.

### Where each record lives

The document is kept as a **deque** spread across files, only ever appended to or
read back from its **ends** — nothing is ever overwritten in the middle:

* **Left of the window = `OUTFCB`** (the `name.$$$` work file).  Scrolling forward
  appends to it (`PAGEOUT`); scrolling back reads the last records *out* of it
  again (`REWIND`).  So `OUTFCB` is both the eventual output file and the
  re-readable left scratch.
* **Right of the window = two contiguous runs:** the stretch just past the cursor
  lives in `WMBACKUP$$$`, and the far tail still lives in the untouched original,
  separated by a single boundary — never a scatter of "changed sectors."

WordMaster tracks all of this with **three record marks** — `OUTREC` (the output
end) and `SRCREC` / `BAKREC` (the two right-side ends) — that `UPDMARK` recomputes
after every gap move, translating the live buffer pointers into document record
numbers (`PTRREC`).  Two ready-flags, `BAKRDY` and the source flag (`005B`), say
whether each right-side file still has data; `RDIN` reads `WMBACKUP$$$` before the
source, so the nearer run is consumed first.

**Routing a record needs no search and no per-sector flag.**  When `PAGEBOT`
evicts the bottom sector it computes a single *balance* number,

```
RECBASE = (source record reached) − (backup record reached) + 7FFF
```

— literally the two files' position counters — and runs it past the two marks.
Because that coordinate moves monotonically as sectors cross the window edge, the
comparison sorts every sector into three **contiguous** zones:

1. **still source-aligned** → the original can hand this position back in place,
   so just *un-read* it (rewind the source); nothing is copied;
2. **already in `WMBACKUP$$$`** → it was written there before → just step `BAKREC`;
3. **new** → `WRRECP` writes it to `WMBACKUP$$$` and extends `BAKREC`.

Reading forward (`FILLBUF`) runs the same comparison in reverse.  So `WMBACKUP$$$`
holds the contiguous stretch the original can no longer supply in place — *edited
bytes and the unedited bytes carried along with them* — and "which file is record
N in?" is answered by arithmetic on the marks, never by inspecting a file.  The
split is by position/alignment, not content: the moment an insert or delete
upstream shifts the document out of step with the original, the disturbed stretch
moves into `WMBACKUP$$$`, while the still-aligned tail stays in the source.

### Records vs. lines

A common stumbling block: those 128-byte records have **nothing to do with lines
of text**.  A record is purely the unit CP/M transfers to and from disk.
WordMaster's *text* is a flat stream of bytes with a carriage-return + line-feed
(`0DH,0AH`) between lines and a `^Z` (`1AH`) at the very end.  A 128-byte cut
falls wherever 128 bytes happen to land — cheerfully in the middle of a line, a
word, or even between a CR and its LF:

```
on disk (128-byte records):  | ..s is a lin | e of text CR LF Anoth | er line CR LF.. |
in the gap buffer (joined):    ..s is a line of text CR LF Another line CR LF..
                                  \________ one line ________/ \____ next ____/
```

When records are read in, `CLNSEC` masks each byte's high bit and stops at the
`^Z`, and the bytes are dropped into the gap buffer **right after the previous
record's bytes**.  The record boundaries simply vanish — the buffer is one
seamless byte stream.

Lines are then found *on the fly*, never stored as such: there is no line table
and no line-length limit.  To move or count lines WordMaster just scans the byte
stream for the LF (`0AH`) — `GOLINE` counts newlines with `NLFWD`/`NLBACK`, the
display measures each line with the column tracker, and pressing Enter inserts a
fresh `CR,LF` pair (`PUTCRLF`).

**A line that straddles a record boundary therefore needs no special handling at
all.**  By the time anything looks at the text the records have already been
concatenated in the buffer, so the boundary it crossed no longer exists — a
single line can span 2, 20, or 200 records with no notion of "continuation."
This decoupling is also why the record counters work regardless of content:
records are a fixed 128 bytes, lines are whatever length you like, and the two
are tracked independently (the final short record is just `^Z`-padded by
`STAGSEC` so the byte stream ends cleanly mid-record).

### Tuning to memory size

At startup `INIT` scales the paging behaviour to the machine (see the block
comment on `PGCONST`).  From `H`, the high byte of `BUFEND` (≈ the buffer size in
256-byte pages):

* `PGSCALE = ((H>>3) + 2) AND 3CH`, `PGSCAL2 = PGSCALE*2` — batch sizing for `SPILL`
* `PGMARGN = max(PGSCALE, 8)` — paging low-water margin (read as `PGMARGN*256` bytes)
* `BUFLO = 1024` (fixed reserve)
* a buffer of ≥ `64H` pages (~25 KB) is "large": `BUFHI = 2048`, `IOBATCH = 16`;
  otherwise `BUFHI = 1024`, `IOBATCH = 8`.

So bigger machines page in larger gulps and keep a deeper margin — fewer, larger
disk transfers per edit.

### The save dance (`ENDEDIT`)

Because the whole file is never in RAM at once, WordMaster can't rewrite it in
place — and it must never destroy the original until the new version is safely
on disk.  It uses the classic ED/WordStar **safe save**: the edited text is
written to a *work file* all along, and finishing is just a pair of directory
renames.

**Set-up (in `INIT`).**  `OUTFCB` begins as a copy of the source file's name,
but its three-character extension is changed to a temporary `$$$`.  So every
sector that spills off `TXTBEG` accumulates in `name.$$$`, while the original
`name.typ` stays untouched and readable as the input side.  `INIT` also
pre-deletes any leftover `name.BAK` first (it briefly points `OUTFCB`'s
extension field, `OUTTYP`, at `BAK` to do so), so the backup rename below can never trip over a
stale file.  `name.$$$` doubles as crash insurance: a power failure mid-edit
leaves the original intact and a partial `name.$$$` on disk.

**Finish (`ENDEDIT`).**

```asm
ENDEDIT:
	CALL	SAVCLO         ; 1. flush the last sector to name.$$$ and close it
	LXI	H,NEWFIL
	MOV	A,M
	ORA	A
	LXI	D,5CH          ; the source FCB
	LXI	H,BAKEXT       ; 'BAK'
	CZ	RENAME         ; 2. (only if NOT a new file) name.typ -> name.BAK
	LXI	D,OUTFCB
	LXI	H,65H          ; the source FCB's original type field
	JMP	RENAME         ; 3. name.$$$ -> name.typ  (the work file takes over)
```

1. **`SAVCLO`** writes the final partial sector and closes `name.$$$`, which now
   holds the complete edited file.
2. **Back up the original.**  `RENAME` the source from its real extension to
   `BAKEXT` (`'BAK'`), turning `name.typ` into `name.BAK`.  The `CZ` makes this
   conditional on `NEWFIL`: a file you just created has no original to preserve,
   so the step is skipped.
3. **Promote the work file.**  `RENAME` `OUTFCB` from `$$$` to the original
   extension — read straight from the source FCB's still-intact type field at
   `0065` — so `name.$$$` becomes `name.typ`, the file you set out to edit.

`RENAME` only swaps the extension: it copies the FCB's current name into the
BDOS "new name" half of the FCB (bytes 16-31), overwrites just the three type
bytes, and calls the BDOS rename (`RENF`, which raises `'RENAME FAILURE'` if the
OS refuses).  Renaming the *old* name leaves bytes 0-15 alone, which is why step
3 can still read the original type at `0065` after step 2 has run.

The pay-off: a save is two directory operations, never a file copy — no second
copy of the text is ever held in memory, and the swap is effectively atomic.
The command-mode exits then pick among the pieces: `E` (end) runs `ENDEDIT` and
deletes the `WMBACKUP$$$` paging scratch file; `H` (end & restart) does the same
and re-inits on the next file; `Q` (quit) and `O` (original) abandon the edit
via `ABORT`, leaving the original — and any earlier `name.BAK` — in place.

---

## 4. Disk I/O: a random-record engine over BDOS

All transfers are **128-byte records**.  WordMaster keeps an absolute record
number in the FCB (`FCB+22/23`) and re-derives the CP/M extent and current
record from it on every access, so files can be **seeked freely** — essential
for `REWIND`.

### How it seeks: random access from sequential CP/M

It is tempting to picture a disk file as a roll of paper tape you can only add
to the end of — which would make "scroll backward" or "shrink the output"
impossible.  That picture is wrong, and seeing why is the key to the whole
design.

A CP/M file is really a **numbered row of 128-byte records** (record 0, 1, 2,
...), like a long row of pigeonholes.  Which record the next read or write
touches is decided by a small **position kept in the FCB** — a control block
that lives in *RAM*, not on disk.  Change that position and the next read or
write simply lands on a different record.  From that, two things that sound
impossible become ordinary:

* **"Rewinding" the original is not an operation at all.**  WordMaster just sets
  the source's position back to an earlier record and reads it again.  The file
  on disk does not change — re-reading a record you have already read is free and
  leaves it exactly as it was.  (That is why the original can safely become the
  `.BAK` later: nothing ever wrote to it.)

* **"Shrinking" the output is not a delete or a truncate.**  There is no
  shredder.  WordMaster simply lowers `OUTREC` — its *own* note of how far the
  real output reaches — and the next time it scrolls forward it **writes new
  bytes over those same records**.  The records are scratch space, reused in
  place.  The file's true length is not decided until `SAVCLO` finally **closes**
  it: CP/M then records in the directory how many records were written, and
  because the output is a brand-new file there are never stale leftovers past the
  end.  (The last record is padded with `^Z`, the text end-marker, so the exact
  byte count inside that final 128-byte record does not matter.)

The neat part is that WordMaster builds this go-anywhere access out of the most
basic operations CP/M offered — **open, close, read-the-next-record,
write-the-next-record** — and nothing fancier.  It never uses CP/M's
random-record calls; those came later, which is why WordMaster runs even on the
earliest CP/M.  "Jump to record N" becomes: make sure the 16 KB drawer (the
*extent*) that holds N is the one currently open — closing the old drawer and
opening the right one if not — then set the position within it.  That bookkeeping
is exactly what `SETREC` does, and it is what lets `REWIND` re-read the output,
`RDIN` re-read the source, and the window slide either way across a file far
bigger than RAM.

### `SETREC` — position an FCB

```asm
SETREC:
	PUSH	B
	MOV	B,A            ; B = mode (write/create vs read)
	PUSH	H
	LXI	H,22H
	DAD	D
	CALL	LDHLI          ; HL = absolute record number (FCB+22/23)
	MOV	A,L
	ANI	7FH
	MOV	C,A            ; C = record within extent (0..127)
	DAD	H
	MOV	A,H            ; A = extent number (high bits)
	LXI	H,0CH
	DAD	D
	CMP	M              ; same extent already open?
	JZ	SETRCR         ;   yes -> just set CR + DMA
	...                    ;   no  -> close old extent, open/create the new one
```

It also sets the DMA address to wherever the caller wants the record (often
straight into the text buffer at `TXTEND`, so reads land in place with no copy).

### The record primitives

| Routine | Job |
|---------|-----|
| `RDSEC` | BDOS read one record into `[HL]`; carry on EOF |
| `RDNEXT` / `RDPREV` | `RDSEC` then record++ / record-- then `RDSEC` |
| `WRSEC` | BDOS write one record from `[HL]` |
| `WRREC` | `WRSEC` + extent creation and `'DISK FULL'` handling |
| `WRRECA` / `WRRECP` | write then advance / poll-break then write |
| `RECINC` / `RECDEC` | adjust the record number by ±1 |

### Calling BDOS

`BDOSC` is the generic "call BDOS with the function number stored inline after
the `CALL`" helper — it reads the byte via its own return address, so the call
site reads naturally:

```asm
RDSEC:
	CALL	GETKEY         ; drain the keyboard while we're here
	XRA	A
	CALL	SETREC
	JC	IOEOF
	CALL	BDOSC
	DB	14H            ; <- BDOS function 14H = read sequential
	ORA	A
	DCR	A
	RNZ
```

`BDOSFN` is the same idea wrapped to preset the DMA to the default `0080H`,
used for the whole-FCB calls (`OPENF`/`CLOSEF`/`DELF`/`MAKEF`/`RENF`).

### Sector staging and cleanup

* `SECBUF` (128 bytes) is the staging area for partial records.
* `STAGSEC` copies a short final line into `SECBUF` and pads the tail with
  `1AH` (`^Z`, CP/M's text EOF) so it can be written as a full sector.
* `CLNSEC` post-processes a freshly read input sector: it strips bit 7 of every
  byte (clearing parity / WordStar soft markers) and stops at the first `^Z`,
  returning the live byte count.

---

## 5. Screen rendering

WordMaster keeps a software model of the screen and repaints lazily — only the
parts that changed, and only as far as pending type-ahead lets it.

### The cursor / window model

| Var | Meaning |
|-----|---------|
| `CURROW` / `CURCOL` | the physical cursor row / column (one 16-bit word) |
| `TXTROWS` | text rows in the window (`HITE - 2`) |
| `WINROW` | the cursor line's row *within* the window (signed; the scroll position) |
| `GOALCOL` | the column vertical motion tries to keep |
| `SCRNOK` / `CURLOK` | "body is up to date" / "cursor line is up to date" flags |
| `REDRAW` / `DSPADJ` | full-redraw-needed / deferred-scroll-fixup flags |

### Terminal output

The lowest layer talks to the BIOS through `BIOSC`, which jumps via the
warm-boot vector at `0001H` plus an offset (`CONST`/`CONIN`/`CONOUT`).  Cursor
addressing is built from ANSI escapes (`CLRSCRN` = `ESC[2J`, `TCURSOR` =
`ESC[row;colH`, `GOROW` moves to a row only when it changed).

`CONOUT` is the character-output workhorse.  It translates unprintables for
display (`ESC`→`'$'`, `DEL`→`'~'`, other controls to `^X`), expands a tab to
spaces, and — crucially — records each tab's width in a per-line **tab
history** (`TABHIST`, walked by `TABPTR`) so that backspacing over a tab
(`BSCHAR`) erases exactly the right number of columns.

### The repaint pipeline (`REFRESH`)

```
REFRESH
  SCRINIT          ; ensure terminal geometry is configured (from F7FFH)
  DRWFLAG          ; are SCRNOK & CURLOK & 269D all set? (nothing to do)
  DSPADJ set?  ->  SCRLFIX        ; reconcile WINROW after an off-window edit
  LAYOUT           ; place the visible lines; scroll so the cursor row fits
                   ;   ('FILE LINE LONGER THAN ENTIRE SCRN' if a line won't fit)
  SCRNOK clear? -> PAINT          ; full body repaint, then set SCRNOK
  CURLOK clear? -> paint the cursor line, reposition
  finish: GOSAV + the insert-mode indicator; set CURLOK
```

`PAINT` clears the screen and streams the buffered text from the window top
through `CONOUT`, one screen line per loop — `GETCNT` for the run before the
gap, `RGET` for the text after it — polling `RPOLL` throughout so a burst of
type-ahead can cut a slow repaint short and stay responsive.

### Measuring the layout (`MEASURE` / `MEASCUR`)

Before painting, `MEASURE` walks the buffer around the cursor and fills a set of
snapshot variables (`WINBOT`, `WINAFT`, `LINTOP`, `CURSPOS`, `BOTROWS`,
`MCROW`).  It is driven by `WINROW` and by `MEASCUR`, which scans the text from
the window's low bound up to the cursor — advancing a virtual column/row with
`STEPPOS` (wrapping at `WID`, expanding tabs) — to find the cursor's exact
screen cell.

A subtle but important detail: `MEASURE` also raises the `PAGEOUT` write-limit
(`WRLIM`) to the window top, so **text that is currently on screen is never
spilled to disk**.  This is where rendering ties back into the virtual buffer.

### Scrolling up and down

Scrolling is just changing **`WINROW`** — the cursor line's row within the
window — and bringing the screen back into agreement.  Four video keys do it
(WM.HLP's wording is "file up/down", meaning the *text* moves on the glass):

| Key | Name | Effect on `WINROW` |
|-----|------|--------------------|
| `^Z` | file up 1 line | `WINROW -= n` (cursor line moves up; a new line appears at the bottom) |
| `^W` | file down 1 line | `WINROW += n` (cursor line moves down; an earlier line appears at the top) |
| `^C` | file up a screen | `WINROW += WINROW+BOTROWS` then page forward (`MVLINED`) |
| `^R` | file down a screen | `WINROW := TXTROWS-1` (cursor to the bottom), scroll back a page |

The interesting part is *how the glass is updated*, and the two directions are
**not symmetric** — because a CRT terminal can only scroll one way cheaply.

**Scrolling forward (`^Z`, text moves up).**  A line feed at the bottom row
makes the terminal scroll up by itself, so WordMaster does an **incremental**
update: it walks the cursor down a line (re-`MEASURE`-ing), and when the cursor
would leave the top it rolls the screen and paints *only the newly exposed
bottom line* — no full repaint:

```asm
KEYZ:                          ; ^Z
	...
ZSTEP:
	LDA	WINROW
	DCR	A
	JP	ZROLL          ; cursor still inside the window -> just step down
	CALL	RPEEKX
	MVI	A,1H
	CALL	MOVEDN         ; move the cursor down one line
	CALL	MEASURE
	CC	SETRDRW
	JMP	ZSTEP
ZROLL:                          ; cursor hit the top: roll the screen
	CALL	REDRAWQ
	...
	LHLD	OLDROW
	CALL	GOROW          ; go to the old cursor row
	...                    ; paint just the one new bottom line (RGET -> CONOUT)
	CALL	FEEDNL         ; emit the LF that scrolls the terminal up
	CALL	DECWROW        ; WINROW--
```

**Scrolling backward (`^W`/`^R`, text moves down).**  No common terminal can
insert a line at the *top*, so there is no cheap trick: `^W` just bumps
`WINROW` and asks for a full repaint —

```asm
KEYW:                          ; ^W
	CALL	GETREP
WSCRL:
	LXI	H,WINROW
	ADD	M
	MOV	M,A            ; WINROW += count
	JMP	MRKDRAW          ; SETRDRW + DSPADJ -> REFRESH repaints the body
```

So `^Z` is light and `^W` is heavy; that asymmetry is a direct consequence of
1978 terminal hardware, not a quirk of the editor.

**Cursor-driven scrolling.**  Moving the cursor (`^E`/`^X`, or any edit) doesn't
call these handlers at all — it just changes the text/cursor, and the next
`REFRESH` notices via `LAYOUT`/`SCRLFIX` that the cursor row no longer fits and
scrolls the window to follow (forward incrementally with `FEEDNL`, backward by
repainting).  `WINROW` going negative is the "cursor scrolled off the top"
signal that `SCRLFIX` reconciles.

**Past the in-RAM window.**  Any of these can scroll beyond the buffered text.
When that happens `SCRLST` repositions the cursor and calls `PAGEDIR`, which
`REWIND`s text back from `OUTFCB` (scrolling backward) or `FILLBUF`s more from
the input file (scrolling forward).  So scrolling a 100 KB file in 8 KB of RAM
just works — the rendering layer and the virtual buffer acting as one.

### Configuring the terminal (the overlay model)

WordMaster has no built-in terminal driver.  The screen is driven by a small
**overlay** assembled separately for each terminal and patched into the binary at
`0180H` — MicroPro's "user-modifiable routines and constants" block (release
1.07).  This repository's `WM.COM` is byte-identical to the deramp `WM100.COM`,
i.e. the **ANSI / VT100** overlay; the original per-terminal sources are kept
under [`overlays/`](overlays/).

**The overlay block (`ORG 180H`).**  Every overlay defines the same handful of
symbols (the addresses are this build's):

| Overlay symbol | Addr | Purpose | This (VT100) build |
|----------------|------|---------|--------------------|
| `OUTCHR` | `01EF` (EQU) | send one byte to the console | — |
| `CLRSCRN` | `0180` | clear screen + home cursor | `ESC [ 2 J`, then `HOME` |
| `TCURSOR` | `0196` | cursor to line L (0=top), col H (0=left) | `ESC [` *L+1* `;` *H+1* `H` |
| `PBEGMEM` | `01B7` | pointer to start of edit-buffer / scratch RAM | `29D5` |
| `HITE` | `01B9` | screen height in rows (`TXTROWS = HITE−2`) | `24` |
| `WID` | `01BA` | screen width in columns | `80` |
| `EREOL` | `01BB` | erase-to-EOL char(s), `0` = do it in software | `ESC [ K` |
| `NOVIO`, `DELCLR`…`DELERE` | — | IMSAI-VIO disable flag; post-op pad delays | (see below) |

The ADM-3A/Soroc overlay, by contrast, makes `CLRSCRN` send `ESC * ^Z` and
`TCURSOR` send `ESC =` *L+20H* *H+20H* — same symbols, different bytes.

**Included overlays** (`overlays/*.ASM`, the authentic MicroPro release-1.07
sources):

| File | Terminal |
|------|----------|
| `HAZ.ASM` | Hazeltine 1500 |
| `LSI.ASM` | Lear-Siegler ADM-3A, Soroc IQ-120, IMSAI VIO |
| `H89.ASM` | Heath / Zenith H89 or H19 |
| `SOL.ASM` | Processor Technology SOL-20 |
| `BEE.ASM` | Beehive 150 / Cromemco 3100 |
| `VG.ASM`  | Vector Graphic FlashWriter II |

**To build a patched `WM.COM`**, assemble the overlay for your terminal and drop
it onto the editor:

```
A>ASM HAZ           ; HAZ.ASM -> HAZ.HEX  (the driver, ORG 180H)
A>DDT WM.COM        ; load the editor at 0100H
-IHAZ.HEX
-R                  ; overlay the HEX onto the image at 0180H
-G0                 ; back to CP/M
A>SAVE 41 WM.COM    ; 10496 bytes = 41 x 256-byte pages
```

— or just use a ready-made `WMxxx.COM` (the deramp distribution ships
`WMSOROC.COM`, `WMLSI.COM`, `WMH89.COM`, …, and `WM100.COM` for VT100/ANSI).  For
a modern CP/M emulator, use `WM100.COM` (this build) and set the host to
VT100/ANSI — no patching needed.  See `overlays/ReadMe.txt` and the bundled
[`Word-Master Manual.pdf`](Word-Master%20Manual.pdf).

**Hand-patching without re-assembling.**  The overlay lands at `0180H` = file
offset `0080H` (a `.COM` loads at `0100H`, so *file offset = address − 0100H*),
so you can poke individual bytes:

| Field | Addr | File offset | Current |
|-------|------|-------------|---------|
| `HITE` | `01B9` | `0x00B9` | `18` (24 rows); `TXTROWS` re-derived on entering video |
| `WID`  | `01BA` | `0x00BA` | `50` (80 cols) |
| `EREOL` | `01BB` | `0x00BB` | `1B 5B 4B FF` (`ESC[K`), `FF`-terminated, ≤5 bytes |
| `CLRSCRN` / `TCURSOR` code | `0180` / `0196` | `0x0080` / `0x0096` | `MVI A,ch` / `CALL OUTCHR` chains |

**The IMSAI VIO auto-geometry (`F7FFH`).**  The overlay's `HITE`/`WID`/`EREOL`
are overridden at startup when an **IMSAI VIO** memory-mapped video board is
present: `SCRINIT` reads the VIO config byte at `F7FFH`, and if it differs from
the cached `TERMID`, `SCRGEOM` sets `WID`/`HITE` from it (bit 0 → 80 vs 40
columns) and forces `EREOL` to `CTL-U` — exactly the overlay comment "set
automatically… when IMSAI VIO video display is in use."  The probe runs only when
`CON:` in the CP/M IOBYTE is `BAT:`/`UC1:` (the gate `SCRGATE` = the overlay's
`NOVIO` flag); for an ordinary `TTY:`/`CRT:` console it is off and the static
overlay values stand.  So `F7FFH` is the VIO board — **not** a ZCPR3 buffer or a
generic terminal table.

---

## 6. The command-mode dispatcher

WordMaster has two faces.  Full-screen **video mode** (entered with `V`, handled
by `VIDEO`) is the WordStar-style editor of section 5.  Underneath it is the
older **command mode** — a terse line-editor command language, in the spirit of
DEC's TECO or CP/M's `ED`, that the macro and start-up machinery are built on.
The dispatcher has two levels.

### The outer loop (`CMDLP`)

```asm
CMDLP:
	LHLD	SAVSP          ; reset the stack -- any ABORT lands right here
	SPHL
	LXI	H,CMDLP        ; ...and re-arm CMDLP as our own return address
	PUSH	H
	CALL	CKBRK          ; consume a pending ^C, flush type-ahead
	CALL	CMDINI         ; reset the paging window for a full-file scan
	...
	CALL	VIDEO          ; (first time only) drop straight into video mode
CMDPRMT:
	MVI	A,'*'
	CALL	CONOUT         ; prompt
	CALL	RDLINE         ; read & edit one command line
	...
	CALL	CMDISP         ; interpret it
```

`CMDLP` re-pushes itself as the return address and reloads the stack from
`SAVSP` on every pass, so any error (`ERRMSG` / `ABORT`) simply unwinds back to
the prompt without special handling.  A handful of one-letter file commands
(`H` end-and-restart, `E` end, `O` original, `Q` quit) are recognised here,
before `CMDISP`, because they restart or end the whole edit.

### Parsing and dispatch (`CMDISP`)

```asm
CMDISP:
	PUSH	B
	PUSH	D
	PUSH	H
	SHLD	CMDPTR
	CALL	CMDINI
	LXI	H,CMDNEXT
	PUSH	H              ; loop back here after each command
CMDSCAN:
	LHLD	CMDPTR
	CALL	CLRCNT         ; default count = 1, direction = forward
	CALL	SKIPWS         ; skip spaces
	...
	CALL	CGETU          ; read the command letter, fold to upper case
	...
	CPI	'>'
	JZ	CMDDONE          ; '>' ends a <...> loop
	CPI	';'
	JZ	SKIPEOL        ; ';' = comment to end of line
```

Each command is parsed the same way:

1. **Count / direction.** Before most letters, `CNUM` reads an optional
   `[+/-][digits | '#']` prefix into `CMDCNT` (the repeat / range count, `1` by
   default, `'#'` = 65535 ≈ "to end of file") and `DIRFLG` (`-` = backward).
   `NOBACK` rejects backward where it makes no sense.
2. **Option.** A leading `/` sets `OPTFLG`, which makes a failed `F`/`N`/`S`/`R`
   abort the enclosing `<...>` loop or `QX` rather than erroring.
3. **The letter.** `CGETU` reads it (upper-cased) and a `CPI`/`JZ` ladder
   (`0556`..`0624`) jumps to the handler.  Unknown letters fall through to
   `' ???'` and the line is re-echoed.

| Group | Commands |
|-------|----------|
| Move | `C` chars · `L` lines · `P` pages · `@` line+type · `B` top/bottom of file |
| Delete | `D` chars · `K` lines |
| Display | `T` type lines · `Z` sleep |
| Insert | `I` insert text · `A` append |
| Search | `F` find · `N` find (whole file) · `S` substitute · `R` replace |
| Repeat | `<...>` loop · `M` macro · `Q…` Q-buffer (section 7) |
| File | `Y` read file in · `W` write lines out · `N!` put a char code |
| Mode/exit | `V` video · `;` comment · `^Q` help · `H`/`E`/`O`/`Q` end/quit · `^C` interrupt |

### One interpreter, reused everywhere

The same `CMDISP` drives more than the prompt.  An `n<...>` **loop**
(`CMDLOOP`) re-runs the bracketed commands `n` times; an `nM...@` **macro** is
the same idea inline; and `QX` (section 7) feeds the Q-buffer's contents back
through `CMDISP`.  Because they all share one interpreter, a macro or loop can
use the full command set — and even nest — which is what makes command mode a
small but real programming language for editing.

---

## 7. The Q-buffer: blocks, repeats, and macros

The **Q-buffer** is WordMaster's one general-purpose register — clipboard,
repeat-text store, *and* macro recorder — implemented as a **second gap buffer**
at the low end of memory, just below the text:

```
 TXTBUF                                                            BUFEND
   | 0 | QBEG ...... QEND |        text + gap (section 1)        | free |
         \___ Q-buffer ___/
```

`QEND` is its insertion point; `QEND == QBEG` means it is empty.  Because the
Q-buffer is simply another `(base,limit)` entry in the pointer array from
section 1, it reuses *all* of the gap machinery: `MKGAP` makes room inside it,
`INSSTR`/`INSBLK`/`CPYGAP` fill it, `PUTHOLE` slides it aside when the text
buffer needs to grow, and `BUFSUM` counts it as bytes-in-use.  `QROOM` guards
its size against the `RESVMEM` (`0D80H`) reserve — overflow raises `'QBUF FULL'`.

The command-mode `Q` verb reads the next letter and dispatches (`QBUFOP`):

```asm
QBUFOP:
	CALL	CGETU          ; the sub-command letter
	...
	CPI	'P'
	JZ	QPUT
	CPI	'X'
	JZ	QEXEC
	...
	CPI	'L'
	JZ	QLOAD
	CPI	'T'
	JZ	QTYPE
	CPI	'K'
	JZ	QKILL
	CPI	'G'
	JZ	QGET
```

| Command | Routine | Effect (per `WM.HLP`) |
|---------|---------|-----------------------|
| `nQP` | `QPUT` | put (cut) *n* lines from the file into the Q-buffer, deleting them |
| `nQG` | `QGET` | get (paste) the Q-buffer into the file, *n* times |
| `nQLtext$` | `QLOAD` | load literal `text` into the Q-buffer |
| `nQT` | `QTYPE` | type the Q-buffer to the console *n* times |
| `QK` | `QKILL` | kill (clear) the Q-buffer (`QEND := QBEG`) |
| `nQX` | `QEXEC` | execute the Q-buffer contents as commands (macro), *n* times |

A leading `/` makes `QP`/`QL` **append** instead of replace — `QCLRNEW` empties
the buffer first only when `/` is absent.  `QPUT` moves each line out of the
text with `QCOPY`, deleting it from the file as it copies, so cut-and-paste is
`nQP` (cut) followed by `QG` (paste) elsewhere.

### Macros

`QX` is the elegant part: it just feeds the Q-buffer's bytes back through the
**command interpreter**.  A macro is therefore nothing more than a stored
command-mode command string — load it with `QL`, replay it with `QX`:

```asm
QEXEC:
	CALL	CKSTACK        ; refuse to recurse the stack to death
	...
QXLOOP:
	LHLD	CMDCNT
	PUSH	H
	CALL	HOLEQ
	LHLD	QBEG
	CALL	CMDISP         ; run the Q-buffer AS commands
	JC	QXNEXT
	JNZ	QXERR          ; ' QX?' on error
QXNEXT:
	POP	H
	SHLD	CMDCNT
	CC	CLRCNT
	CALL	CNTDEC
	JNZ	QXLOOP          ; repeat CMDCNT times
```

`CMDISP` here is the very same interpreter the top-level `CMDLP` loop uses, so a
macro can do anything you could type at the `*` prompt — including `<...>`
repeat loops (`CMDLOOP`) and even a nested `QX`.  `CKSTACK` bounds the
recursion: a runaway macro reports `'STACK OVFL'` rather than crashing, and a
command error inside the macro reports `' QX?'`.  The whole replay runs `CMDCNT`
times.

---

## 8. Putting it together — typing a character

A single keystroke exercises all four subsystems:

1. **Input.** The key is read from the type-ahead ring (`GETBUF` ← `KBRING`),
   which `GETKEY` has been filling opportunistically during idle moments and
   long operations (so nothing is lost).
2. **Buffer manipulation.** `INSCHR` → `PUTGAP` stores it at `GAPBEG`.
3. **Virtual buffer.** If the gap was empty, `PUTGAP`→`GAPRSV`→`MKGAP`→`MKROOM`
   pages a batch of text out to `OUTFCB` (`SPILL`) to free RAM — invisibly.
4. **Disk I/O.** That spill is `PAGEOUT`→`WRRECP`→`WRREC`→`WRSEC`→`SETREC` +
   `BDOSC 15H` (write sequential).
5. **Rendering.** The edit clears `SCRNOK`/`CURLOK`; the next `REFRESH` runs
   `MEASURE` + `LAYOUT`, repaints the affected line through `CONOUT`, and
   `GOSAV`s the cursor back.

The result is a full-screen editor, with seekable virtual files and
type-ahead, running in about 10 KB on a machine that may have less RAM than the
file being edited — which in 1978 was the whole point.

---

*See `WM.ASM` for the fully annotated source and `PROJECT.md` for the build /
verify steps (`disasm.py` regenerates `WM.ASM`; `build.py` reassembles it under
CP/M and confirms a byte-exact match against the original `WM.COM`).*
