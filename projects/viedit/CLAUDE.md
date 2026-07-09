# VIEDIT — simdrive build port

The "VIEDIT" vi-style CP/M editor, built with M80 + L80 on the **real
`altair8800` simulator** via `simdrive`. This is the port of the cpm_sim
`viedit2/` project (`build_vi.py` / `smoke_vi.py`) to the SIMH-backed driver.
Every "viedit2" reference in the migrated sources and docs was renamed to
"viedit".

## Build and test

```bash
../../simdrive/run build_vi.py          # build VIEDIT.COM (M80/L80), full speed
../../simdrive/run build_vi.py KEYTST   # key-decoder test stub
../../simdrive/run smoke_vi.py          # full-screen smoke test, slow throttle
```

`build_vi.py` produces `VIEDIT.COM` (19200 bytes) and `VIEDIT.SYM` here. The
build is reproducible — two builds differ only in the embedded build-timestamp
string (`src/VIBLD.INC`). `smoke_vi.py` boots VIEDIT on test files, renders the
VT100 screen, drives command/insert-mode keys, and checks the screen + save
round-trips.

## How it works

- Sources live in `src/` (the `VI*.MAC` modules + `VI.INC`, CRLF line endings).
- `TEMPLATE.DSK` is a pristine CP/M system disk that already carries M80/L80;
  the build copies it to a fresh working image, then drives the simulator.
- Source files are moved onto the CP/M disk with **R** (`R src/*.MAC`), and
  `VIEDIT.COM` / `VIEDIT.SYM` are pulled back with **W** — everything goes
  through the simulator's SIMH pseudo device; the disk image is never edited
  file-by-file.
- `altair8800.ini` boots `dsk0` **unthrottled** for the build (M80/L80 are
  CPU-bound, so full host speed is fastest).
- The smoke test gives **each editor its own disk image + ini**, booted at a
  **slow `10K/1` throttle** and with WRU remapped (`set console wru=1c`) so the
  editor's `^E` reaches the guest instead of escaping to `sim>`. The slow
  throttle widens the editor's per-character input timeout so the DSR reply and
  arrow keys arrive intact over the pty (see the repo `SIMULATOR.md` "Driving
  full-screen programs").

## Documentation

`README.md` (overview) and `VIEDIT.md` (the end-user manual) describe the
editor itself, not the port. Each `.pdf` is the rendered form of its `.md` and
they are **committed as synced pairs** — regenerate the PDF whenever you edit
the Markdown:

```bash
pandoc VIEDIT.md -f gfm -s --embed-resources -c vi.css -o VIEDIT.html
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
  --headless=new --disable-gpu --no-pdf-header-footer \
  --print-to-pdf=VIEDIT.pdf "file://$PWD/VIEDIT.html"
rm VIEDIT.html
```

## Port notes (differences from the cpm_sim original)

The cpm_sim `smoke_vi.py` ran an in-process Python emulator, so it could keep
dozens of independent editors alive and peek their disk images directly. The
real simulator is a heavyweight OS process and the **W** utility needs the CCP
prompt, so the port adapts the `Editor` harness:

- **One real `altair8800` process per editor.** A concurrency cap (`_MAX_LIVE`)
  evicts the oldest editor when exceeded. The test body's deepest reach-back (an
  editor reused while others are created in between) is **17**, so a cap of
  **18–24** is needed for a fully clean run; it is currently set to **4** to
  avoid starving the host, which causes the long-reach-back cases to report
  spurious failures. Raise `_MAX_LIVE` toward ~24 for a clean full run.
- **`diskfile()`** brings the editor back to the `A0>` prompt (the file was
  already `:w`-saved) and then reads it out with **W**, instead of peeking the
  in-process disk image.
- Last full run at `_MAX_LIVE = 24`: **321 passed, 4 failed**. The 4 outstanding
  failures (`<< removes the leading tab`, `^G of empty file is 1 of 1`, and the
  two `quit deletes VIB/VIA.$$$` scratch-file checks) are still being chased
  down — the first two look like settle-timing, the last two like the
  DIR-based scratch-file probe replacing the original direct disk read.

## Files

| Path | What |
|------|------|
| `README.md` / `README.pdf` | overview: what VIEDIT is, running it, limitations, build |
| `VIEDIT.md` / `VIEDIT.pdf` | the full end-user manual |
| `vi.css` | print stylesheet for the PDF render |
| `build_vi.py` | the build driver (simdrive, full speed); targets VIEDIT / KEYTST / SCRTST |
| `smoke_vi.py` | the full-screen smoke test (per-editor sims, slow throttle) |
| `src/VI*.MAC`, `src/VI.INC` | VIEDIT source modules |
| `src/VIEDIT.SUB` | `SUBMIT VIEDIT` build script for assembling on a real CP/M system (not used by `build_vi.py`, but kept in step with it) |
| `TEMPLATE.DSK` | clean CP/M + M80/L80 (build input) |
| `altair8800.ini` / `smoke.ini` | boot config (build / reference) |

`VIBLD.INC` (build-stamp), the working `CPM22-8MB-56K-SIM.DSK`, `*.REL`,
`*.PRN`, the `VIEDIT.COM`/`.SYM` (and KEYTST/SCRTST) outputs, and the smoke
test's per-editor scratch are regenerated each run and gitignored.

## Status

- **Build:** ported and reproducible (VIEDIT, KEYTST). `SCRTST` is a stale
  Phase-2 stub inherited from the source repo — its `VISCREEN` references
  `MKDEL`/`MKINS`, which now exist only in the full VIEDIT link, so it fails to
  link (pre-existing in cpm_sim, not introduced by the port).
- **Smoke test:** ported and running — **321/325 passing** at `_MAX_LIVE = 24`;
  4 failures outstanding (see Port notes).
