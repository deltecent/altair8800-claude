# NOTEPAD — simdrive build port

The "Notepad" CP/M editor (always-insert variant of viedit), built with M80 +
L80 on the **real `altair8800` simulator** via `simdrive`. This is the port of
the cpm_sim `notepad/build_np.py` to the SIMH-backed driver.

## Build

```bash
../simdrive/run build_np.py
```

Produces `NOTEPAD.COM` (10240 bytes) and `NOTEPAD.SYM` here. Verified
byte-identical to the cpm_sim build except the embedded build-timestamp string.

## How it works

- Sources live in `src/` (the `NP*.MAC` modules + `NP.INC`, CRLF line endings).
- `TEMPLATE.DSK` is a pristine CP/M system disk that already carries M80/L80;
  the build copies it to a fresh working image, then drives the simulator.
- Source files are moved onto the CP/M disk with **R** (`R src/*.MAC`), and
  `NOTEPAD.COM` / `NOTEPAD.SYM` are pulled back with **W** — everything goes
  through the simulator's SIMH pseudo device; the disk image is never edited
  file-by-file.
- `altair8800.ini` boots `dsk0` unthrottled (M80/L80 are CPU-bound, so full host
  speed is fastest; the build runs in ~10s).

## Files

| Path | What |
|------|------|
| `build_np.py` | the build driver (simdrive) |
| `src/NP*.MAC`, `src/NP.INC` | NOTEPAD source modules |
| `src/NOTEPAD.TXT` | end-user manual, shipped on the disk |
| `TEMPLATE.DSK` | clean CP/M + M80/L80 (build input) |
| `altair8800.ini` | boot config |

`NPBLD.INC` (build-stamp), the working `CPM22-8MB-56K-SIM.DSK`, `*.REL`, and the
`NOTEPAD.COM`/`.SYM` outputs are regenerated each build and gitignored.

## Status

- **Build:** ported and verified (byte-identical COM).
- **Smoke test:** not yet ported — the full-screen editor test needs
  output-quiescence detection and a DSR (cursor-position) responder added to
  `simdrive` first (see the repo `SIMULATOR.md` shared-console notes).
