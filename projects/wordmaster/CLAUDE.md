# WordMaster

A byte-exact disassembly of **WordMaster 5.55A** (`WM.COM`), driven through the
**SIMH `altair8800` simulator** via `simdrive`. See `PROJECT.md` for the goal,
file layout, and build/verify steps.

## How this project is driven

All interaction goes through the real simulator — no DSK-image surgery. The
`simdrive` driver (`../../simdrive/simdrive.py`) boots CP/M, types at the console,
and uses the **R** / **W** utilities to move files between this directory (the
host) and the CP/M disk.

Run any driver script with the bundled interpreter:

```bash
../../simdrive/run myscript.py    # = the venv python, with simdrive importable
```

## Files here

- `altair8800.ini` — boot config (controller + `boot`). Edit to change disk/controller.
- `CPM22-8MB-56K-SIM.DSK` — the CP/M disk image this project boots.
- `PROJECT.md` — the project's goal, source files, and build steps.
- your `.ASM` / `.MAC` source, plus driver/test `.py` scripts.

## The loop

1. Write source on the host with `sim.put()` (CRLF-normalized — CP/M `ASM`
   loops forever on LF-only files; see SIMULATOR.md "Line endings").
2. `R` it onto the disk, assemble (`ASM`/`LOAD` or `M80`/`L80`), run.
3. `W` results (`.COM`, `.PRN`, `.SYM`) back to the host to inspect.
4. Debug with `^E` → breakpoints / `S` / `N` / `C` / `REG` / `M` (see SIMULATOR.md).

See `../../SIMULATOR.md` for the full API and toolchain rules.
