# NOTEPAD — simdrive build port

The "Notepad" CP/M editor (always-insert variant of viedit), built with M80 +
L80 on the **real `altair8800` simulator** via `simdrive`. This is the port of
the cpm_sim `notepad/build_np.py` to the SIMH-backed driver.

## Build and test

```bash
../../simdrive/run build_np.py     # build NOTEPAD.COM (M80/L80), full speed
../../simdrive/run smoke_np.py     # 46-assertion full-screen smoke test, slow throttle
```

`build_np.py` produces `NOTEPAD.COM` (10240 bytes) and `NOTEPAD.SYM` here,
verified byte-identical to the cpm_sim build except the embedded build-timestamp
string. `smoke_np.py` boots NOTEPAD on test files, renders the VT100 screen,
drives keystrokes, and checks the screen + save round-trips — the same 46
assertions as the cpm_sim original, **46 passed, 0 failed**.

## How it works

- Sources live in `src/` (the `NP*.MAC` modules + `NP.INC`, CRLF line endings).
- `TEMPLATE.DSK` is a pristine CP/M system disk that already carries M80/L80;
  the build copies it to a fresh working image, then drives the simulator.
- Source files are moved onto the CP/M disk with **R** (`R src/*.MAC`), and
  `NOTEPAD.COM` / `NOTEPAD.SYM` are pulled back with **W** — everything goes
  through the simulator's SIMH pseudo device; the disk image is never edited
  file-by-file.
- `altair8800.ini` boots `dsk0` **unthrottled** for the build (M80/L80 are
  CPU-bound, so full host speed is fastest; the build runs in ~10s).
- `smoke.ini` boots `dsk0` at a **slow `10K/1` throttle** for the test, and
  remaps WRU (`set console wru=1c`) so the editor's `^E` (end-of-line) reaches
  the guest instead of escaping to `sim>`. The slow throttle widens the editor's
  per-character input timeout so the DSR reply and arrow keys arrive intact over
  the pty (see the repo `SIMULATOR.md` "Driving full-screen programs").

## Files

| Path | What |
|------|------|
| `build_np.py` | the build driver (simdrive, full speed) |
| `smoke_np.py` | the 46-assertion full-screen smoke test (slow throttle) |
| `src/NP*.MAC`, `src/NP.INC` | NOTEPAD source modules |
| `src/NOTEPAD.TXT` | end-user manual, shipped on the disk |
| `TEMPLATE.DSK` | clean CP/M + M80/L80 (build input) |
| `altair8800.ini` / `smoke.ini` | boot config (build / test) |

`NPBLD.INC` (build-stamp), the working `CPM22-8MB-56K-SIM.DSK`, `*.REL`, and the
`NOTEPAD.COM`/`.SYM` outputs are regenerated each build and gitignored.

## Status

- **Build:** ported and verified (byte-identical COM).
- **Smoke test:** ported and passing — **46 passed, 0 failed**, using the
  `enable_dsr` + `run_until_quiet` full-screen support added to `simdrive`.
