# Altair8800 CP/M Debugging Environment — Usage Guide

This is the **SIMH-backed** counterpart to the `cpm_sim` Python emulator. Instead
of emulating the 8080 in Python, it drives the real `altair8800` simulator
binary under a pty (via `pexpect`) and gives you the same kind of debugging
environment: boot CP/M, type at the console, set breakpoints, single-step,
inspect registers and memory, and move files between host and CP/M.

Everything goes **through the simulator** — there is no DSK-image surgery. Host
files are moved on and off the CP/M disk with the **R** and **W** utilities,
which talk to the simulator's SIMH pseudo device.

The `altair8800` binary is found on your `PATH` by default (override with the
`SIM` env var or `sim=` argument). Repo layout:

- **Driver:** `simdrive/simdrive.py` (class `AltairSim`)
- **Screen emulator:** `simdrive/vt100.py` (host-side post-processor, unchanged from `cpm_sim`)
- **Setup:** `setup.sh` — creates `simdrive/.venv` with `pexpect` (run once)
- **Interpreter:** `simdrive/.venv`; run scripts with `simdrive/run`
- **Project template:** `projects/project_template/`
- **Examples:** `simdrive/examples/` (`hello_asm.py`, `breakpoint.py`, `smoke_test.py`)

> **Not limited to 88-DCDD / 88-2SIO.** The boot device, console board, and
> extra drives all come from the project `.ini`. The simulator supports DSK,
> HDSK, FDCP (FDC+), ICOM, TARBELL, and VFII storage and M2SIO0/1, PMMI, ACR,
> SIO, VDM1 I/O. See "Other controllers" below.

---

## Quick Start

One-time setup (creates the venv with `pexpect`):

```bash
cd altair8800-claude
./setup.sh
```

Then run any driver script with the bundled interpreter (keeps `simdrive`
importable):

```bash
cd altair8800-claude/simdrive
./run examples/hello_asm.py        # = .venv/bin/python, PYTHONPATH=simdrive
```

A minimal session:

```python
from simdrive import AltairSim

with AltairSim("altair8800.ini", cwd="myproject") as sim:
    sim.boot()                       # wait for the CP/M ready prompt
    sim.put("HELLO.ASM", source)     # write host source (CRLF-normalized)
    sim.rfile("HELLO.ASM")           # R: host -> CP/M
    print(sim.cmd("ASM HELLO"))      # run a CP/M command, capture its output
    print(sim.cmd("LOAD HELLO"))
    print(sim.cmd("HELLO"))          # run the program
    sim.wfile("HELLO.PRN", "T")      # W: CP/M -> host (text)
```

`AltairSim` spawns the binary with the given `.ini` (which attaches disks and
boots). It runs in `cwd` — **R and W transfer files relative to `cwd`, so point
it at your project directory.**

---

## The ready prompt is configurable

Different CP/M builds print different prompts: the 8MB serial-drive BIOS shows
`A0>` (drive + user number), stock CP/M shows `A>`, and after a drive/user
change you see `B>`, `C15>`, etc. The driver never hardcodes one — the default
prompt is a regex matching all of them:

```python
DEFAULT_PROMPT = r"\r?\n[A-P][0-9]*>"   # A>  A0>  B>  C15> ...
```

anchored to a line boundary so a bare `A>` inside program output can't be
mistaken for the prompt. Override per project for a monitor or other OS:

```python
sim = AltairSim("monitor.ini", prompt=r"\r?\n\.")   # e.g. a ROM monitor "."
```

The same prompt marks "command finished" in `send_expect`/`cmd`, so changing it
once updates boot, command-completion, and the test harness together.

---

## AltairSim API

### Construction & lifecycle

```python
AltairSim(ini=None, *, sim=None, cwd=None,    # sim default: $SIM or PATH altair8800
          prompt=DEFAULT_PROMPT, sim_prompt="sim> ",
          timeout=60, logfile=None, wru=0x05)
```

`logfile=sys.stdout` tees all console traffic so you can watch live (pass an
`io.StringIO` to capture it for the VT100). `wru` is the simulator's
interrupt-to-`sim>` character — see "Driving full-screen programs". Use as a
context manager (quits on exit) or call `sim.quit()` / `sim.close()`.

### Guest console

| Method | Purpose |
|--------|---------|
| `boot(prompt=None)` | wait for the ready prompt after the ini's `boot` |
| `send(text)` | send raw text to the console (no CR added) |
| `expect(pattern)` | run until regex `pattern` appears; returns the text |
| `send_expect(text, pattern=None)` | send, then wait for `pattern` (default: prompt) |
| `cmd(line)` | type `line`+CR, wait for the prompt, return the output |

`cmd` and `send_expect` are the workhorses — equivalent to `cpm_sim`'s
`send_expect`. They return the console text up to the prompt, so you assert on
it directly.

### Full-screen programs

| Method | Purpose |
|--------|---------|
| `enable_dsr(rows, cols)` | answer the editor's `ESC[6n` terminal-size probe as a (rows×cols) VT100 |
| `run_until_quiet(quiet=0.3)` | run until output is silent for `quiet`s (the screen has settled); also answers DSR queries |

See "Driving full-screen programs" below.

### File transfer (R / W)

| Method | Purpose |
|--------|---------|
| `put(name, text, convert=True)` | write a host file into `cwd` (CRLF-normalized) ready to `rfile` |
| `rfile(spec, lower=False)` | **R**: copy a host file onto the CP/M disk |
| `wfile(spec, mode=None)` | **W**: copy a CP/M file out to the host (`mode` = `"B"`/`"T"`) |

`spec` is whatever R/W accept: `hello.asm`, `a:*.com`, `src/x.mac`, etc. R/W
auto-treat `.COM/.REL/.DAT` as binary. See "File transfer" below for details.

### Debugging (the `sim>` layer)

| Method | sim> equivalent | Purpose |
|--------|-----------------|---------|
| `to_sim()` | `^E` | escape a running guest to the `sim>` prompt |
| `sim(command)` | — | run one raw `sim>` command, return its output |
| `brk(addr, kind)` | `BREAK` | set breakpoint — `kind` `"e"` exec / `"m"` memory / `"i"` opcode |
| `nobrk(addr, kind)` | `NOBREAK` | clear breakpoint(s) |
| `cont()` | `C` | continue a *mid-program* stop; returns `('prompt'|'break', out)` |
| `resume()` | `C` + reprime | continue an *idle-at-prompt* guest so you can type again |
| `run_to_break(line)` | — | type a guest command, stop at the prompt **or** a breakpoint |
| `go(addr)` | `G addr` | start execution at `addr` |
| `step(n=1)` | `S` | single-step; returns parsed registers |
| `next(n=1)` | `N` | step **over** a CALL; returns registers |
| `regs()` | `REG` | registers as a dict (see below) |
| `examine(spec)` | `E` | raw examine of a register/range |
| `mem(addr, n)` | `E a-b` | read `n` bytes → `bytearray` |
| `dump(addr, end)` | `M` | human-readable hex+ASCII dump |
| `deposit(addr, val)` | `D` | write one byte |
| `enable_history(size)` | `SET CPU HISTORY=` | turn on instruction history (≥16) |
| `history(n)` | `SHOW CPU HISTORY=` | last `n` instructions as dicts |

`regs()` returns `{C,Z,M,E,I, A, B, D, H, SP, PC}` — the flag bits (0/1) and
registers (`B`/`D`/`H` are the BC/DE/HL pairs), all integers. Parsed from the
DDT-style line `C0Z1M0E1I1 A=00 B=007F D=DF06 H=EA0E S=EA37 P=FA6D NOP`.

---

## File transfer through the SIMH pseudo device

The `SIMH` device gives CP/M direct access to the **host filesystem**, relative
to the simulator's working directory (`cwd`). The R and W programs on the disk
use it:

```
A0>R HELLO.ASM       copy host HELLO.ASM onto the CP/M disk
A0>R a:*.com         copy all host .COM files to drive A:
A0>W PIP.COM         copy CP/M PIP.COM out to the host (.COM ⇒ binary)
A0>W NOTES.TXT T     copy out as a text file
```

This replaces `cpm_sim`'s `disk.write_file` / `disk.extract_file` entirely and
matches how a real machine moves files — no DSK-image manipulation. After a `W`,
the file simply exists in `cwd` on the host; after `cmd("MYPROG")` writes a CP/M
file, `wfile("OUT.DAT")` brings it out.

> The SIMH device borrows I/O ports 12H/13H during transfers. M2SIO1 lives at
> 12H, so if a project uses a second serial port, expect transient interaction
> during R/W (the device only borrows the ports while a transfer is running).

---

## Debugging workflow

The simulator multiplexes a **single console** between the running guest and the
`sim>` command interface; `^E` switches from guest to `sim>`, a command like `C`
switches back. The driver models this with the `_in_sim` state and the methods
above.

### Breakpoint, then inspect

```python
sim.boot()
sim.rfile("FOO.ASM"); sim.cmd("ASM FOO"); sim.cmd("LOAD FOO")

sim.enable_history(64)
sim.brk(0x0100, "e")              # break at the TPA entry (escapes to sim>)
sim.resume()                      # resume the idle guest, console re-primed
why, _ = sim.run_to_break("FOO")  # type FOO; CCP jumps to 0100H -> BP fires
assert why == "break"

r = sim.regs()                    # {'PC': 0x100, 'A': .., 'SP': .., 'Z': 1, ...}
print(sim.dump(0x0100, 0x010F))   # hex+ASCII of the loaded program
for _ in range(3):
    print(hex(sim.step()["PC"]))  # single-step
for h in sim.history(5):
    print(h["text"])              # what led here

sim.nobrk(0x0100, "e")
sim.cont()                        # run to completion
```

### Breakpoint kinds

- `brk(addr, "e")` — execution: stop when PC reaches `addr`.
- `brk(addr, "m")` — memory access: stop when `addr` is read/written (great with
  history: "what touched 5C00?").
- `brk(opcode, "i")` — instruction: stop on any instruction whose first byte is
  `opcode`.

### ⚠️ Known limitation: the shared-console re-prime

When you `^E` to interrupt a guest that is **idle at the prompt** and later
continue, SIMH reconfigures the host terminal and flushes pending input — so the
first keystrokes after the continue are dropped and CP/M's console read stalls.
`resume()` works around this by resending CRs until the prompt reappears (an
empty CCP command line), which re-syncs console input. This is why there are two
"continue" methods:

- **`cont()`** — resume a *mid-program* stop to run on (no CRs injected, so a
  running program can't eat them). Returns at the next prompt or breakpoint.
- **`resume()`** — resume an *idle-at-prompt* guest when you intend to **type**
  next. Re-primes the console.

`send()`/`cmd()`/`rfile()`/`wfile()` auto-call `resume()` if you're still parked
at `sim>` after an inspection, so guest commands Just Work after a debugging
detour.

This re-prime is a stopgap specific to driving the **shared** console
programmatically; it does not match interactive-terminal behavior and will be
revisited once the simulator's TMXR (separate-console) support lands, at which
point the guest console can move to its own channel and the workaround goes away.

---

## Driving full-screen programs (editors)

A full-screen CP/M program (a screen editor) never returns to `A0>` while
running and addresses the cursor with escape sequences. Three things make it
drivable; `projects/notepad/smoke_np.py` is a complete worked example.

**1. Capture the screen.** Pass an `io.StringIO` as `logfile` so all console
output is teed to it, then feed it to the bundled `VT100` to get a rendered
grid, cursor position, and reverse-video map:

```python
import io
from vt100 import VT100
cap = io.StringIO()
sim = AltairSim("smoke.ini", cwd=proj, logfile=cap, wru=0x1c)
sim.boot(); sim.rfile("EDIT.COM"); sim.rfile("FILE.TXT")
sim.enable_dsr(24, 80)               # answer the terminal-size probe
cap.seek(0); cap.truncate(0)         # so the grid reflects only the editor
sim.send("EDIT FILE.TXT\r")
sim.run_until_quiet()                # let it draw and settle
v = VT100(24, 80); v.feed(cap.getvalue())
print(v.render()); print(v.row, v.col)
sim.send("X"); sim.run_until_quiet() # a keystroke, then wait for the redraw
```

**2. `enable_dsr(rows, cols)` — terminal-size probe.** Editors discover the
screen size by homing the cursor to `ESC[999;999H` then asking where it landed
(`ESC[6n`, Device Status Report). A real terminal clamps and replies
`ESC[rows;colsR`; under a pty nothing answers, so the program hangs or mis-sizes.
`enable_dsr` makes `run_until_quiet` watch for the query and send the reply.

**3. `run_until_quiet(quiet=0.3)` — quiescence instead of a prompt.** With no
`A0>` sentinel, this reads output until it stays silent for `quiet` seconds (the
program finished redrawing and parked polling the keyboard). It is the
full-screen analog of `cmd`'s "wait for the prompt".

### Two timing rules

- **Slow the throttle for interactive work.** The DSR reply and multi-byte keys
  (arrow keys) travel over the pty with real latency, and the guest reads each
  byte under a bounded per-character timeout. If the simulator runs fast, that
  timeout elapses in too little wall-clock and the reply arrives mid-read (its
  tail then leaks in as typed text). A slow throttle (`set throttle 10K/1`)
  widens the window so input arrives intact. Use the **opposite** for builds:
  run M80/L80/ASM **unthrottled** (full host speed) since they take no console
  input mid-run — see `projects/notepad/altair8800.ini` (build) vs `projects/notepad/smoke.ini`
  (test).

- **Remap WRU if the program needs `^E`.** The simulator's interrupt-to-`sim>`
  character defaults to `^E` (0x05) — the same key many editors use for
  end-of-line. Remap it with `set console wru=<hex>` in the ini (e.g.
  `set console wru=1c` for `^\`) and pass the matching `wru=0x1c` to `AltairSim`
  so `to_sim()`/breakpoints use the new char while `^E` reaches the guest.

> Reading guest memory mid-session (`mem`/`regs`) uses `^E` to reach `sim>`,
> which stops the editor and triggers the shared-console issue above. Do it only
> on an editor instance you are about to discard (as the smoke test does for its
> one `NEDIT` geometry check), not one you will keep typing into.

---

## Other controllers and machine config

The `.ini` defines the machine. The template boots MITS 88-DCDD:

```
set throttle 50K/1
attach dsk0 CPM22-8MB-56K-SIM.DSK
boot dsk0
```

**Throttle:** use `50K/1` for fast builds and debugging; use `500/1` only when
you need period-accurate ~2 MHz machine timing. (`set throttle` replaces the old
`set speed`, which this build does not understand.)

To boot a different controller, swap the storage lines. Examples from the
simulator docs:

```
; SD Systems VersaFloppy II
set cpu 48k
set rom nodbl
set sbc200 enable
set vfii enable
attach vfii0 SDOS-18B-SSDDR-256-32K.DSK
boot vfii

; Tarbell MDL-1011 (single density)
set cpu 48k
set rom nodbl
set tarbell enable
set tarbell model=sd
attach tarbell0 CPM22-48K-SSSD.DSK
boot tarbell0
```

A different CP/M will likely use a different ready prompt — set `prompt=` on
`AltairSim` to match (e.g. stock CP/M's `A>`).

---

## Toolchains: `ASM`/`LOAD` vs `M80`/`L80`

Same assemblers as `cpm_sim`, same rules. **There is no auto-detection — you
choose** by which commands you send and which source extension you use.

| | CP/M `ASM` + `LOAD` | Microsoft `M80` + `L80` |
|---|---|---|
| Source ext | `.ASM` | `.MAC` |
| Origin | `ORG 0100H` in source | `CSEG`; L80 places it at 0100H |
| Intermediate | `.HEX` | `.REL` |
| Final step | `LOAD` (HEX→COM) | `L80` (link REL→COM) |
| Multiple modules / libraries / macros | no | yes |

- Single, small, self-contained program → **`ASM`/`LOAD`**.
- Multi-file, links `.REL`/a library, or needs real macros → **`M80`/`L80`**.

```
A0>ASM HELLO          A0>M80 FOO,FOO=FOO       ; .MAC -> .REL (+ .PRN)
A0>LOAD HELLO         A0>L80 FOO,FOO/N/E       ; link -> FOO.COM
A0>HELLO
```

M80/L80 hard-won rules (carried over from `cpm_sim`):

- **6-char global truncation** — L80 keeps only the first 6 characters of a
  `PUBLIC`/`EXTRN` symbol. Collisions report `%Mult. Def. Global` but **still
  write a `.COM`**. Treat any L80 `%` line as a build failure.
- **`EXTRN` or silent address 0** — referencing an external symbol without
  `EXTRN` assembles to `0000H` (warm-boot) with no error. `EQU` constants can't
  be `EXTRN`'d — share them via an `.INC` `INCLUDE`.
- **`END` names the entry point** in the first-linked module only; bare `END`
  elsewhere. **Never `ORG 0100H` in a `.MAC`** (produces an ASEG L80 can't place
  — the `.COM` hangs); use `CSEG`.
- **127-char command-line limit** — the whole `L80 mod1,...,out/Y/N/E` line must
  fit, or it's silently truncated. Add `/Y` to emit a `.SYM` for breakpoints.

### Line endings — important

CP/M tools (`ASM`, `ED`, `M80`) need **CRLF**. Feeding LF-only source to `ASM`
makes it loop forever. `sim.put(name, text)` CRLF-normalizes by default; the
module function `simdrive.crlf(text)` does the conversion if you write files
yourself. R/W themselves transfer raw bytes (no translation).

---

## Testing

Write tests as plain Python scripts that boot a fresh disk, build/run the
program, and assert on what it produced — the same pattern as `cpm_sim`. A simple
line-oriented example is `examples/smoke_test.py`; a full-screen example driving
a 46-assertion editor suite is `projects/notepad/smoke_np.py`. The four ways to observe
the guest:

1. **Console text** — assert on `cmd(...)` / `send_expect(...)` output directly.
2. **Screen** — drive with `enable_dsr` + `run_until_quiet` and feed the captured
   output through `vt100.VT100` for full-screen (editor) programs; assert on
   `render()`, a row, cursor (`row`/`col`), or `hl_cols`. See "Driving full-screen
   programs".
3. **Memory** — `mem(addr, n)` / `regs()` to check internal state at a breakpoint
   (mid-session reads use `^E`; only on a soon-discarded instance).
4. **Disk round-trip** — `wfile(...)` then read the host file and compare bytes
   (strip the `0x1A` EOF padding for text files).

Start each run from a pristine disk copy so tests can't contaminate each other
(copy a fresh image per run). On any failure or crash, return the simulator to
`sim>` and quit it so no `altair8800` processes linger — `AltairSim.quit()` does
this (and force-kills on fallback); call it from a `try/finally` (or use the
`with` context manager). End a suite by printing `N passed, M failed` and exiting
non-zero on failure so it composes with `&&`/CI.

---

## Creating a new project

```bash
cp -R projects/project_template projects/myproject
cp /path/to/bootable.DSK myproject/CPM22-8MB-56K-SIM.DSK
# edit myproject/CLAUDE.md and PROJECT.md
```

Then write driver/test scripts in `myproject/` and run them with
`simdrive/run`. The driver's `cwd` should be `myproject/` so R/W see your files.
