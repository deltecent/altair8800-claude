# altair8800-claude

A CP/M debugging environment built on the **SIMH `altair8800` simulator** — the
SIMH-backed counterpart to the `cpm_sim` Python emulator. It drives the real
`altair8800` binary under a pty (via `pexpect`) so you can boot CP/M, type at the
console, set breakpoints, single-step, inspect registers and memory, and move
files between host and CP/M — all **through the simulator**, with no DSK-image
surgery.

## Requirements

- The **`altair8800`** binary on your `PATH` (or set `SIM=/path/to/altair8800`,
  or pass `sim=` to `AltairSim`).
- A bootable CP/M `.DSK` image (the examples use `../cpm22/mkcpm/`; override with
  `SIMDRIVE_DSK`).
- Python 3 (the setup script handles `pexpect`).

## Setup (once)

The system Python is PEP-668 "externally managed", so `pexpect` goes in an
isolated venv:

```bash
cd altair8800-claude
./setup.sh
```

## Quick start

```bash
cd altair8800-claude/simdrive
./run examples/hello_asm.py     # assemble + run HELLO, all through the simulator
./run examples/breakpoint.py    # break at 0100H, step, inspect registers/memory
./run examples/smoke_test.py    # the test-harness pattern (asserts, exits non-zero on fail)
```

A minimal driver session:

```python
from simdrive import AltairSim

with AltairSim("altair8800.ini", cwd="myproject") as sim:
    sim.boot()                    # wait for the CP/M ready prompt (A0> / A> / ...)
    sim.put("HELLO.ASM", source)  # write host source (CRLF-normalized)
    sim.rfile("HELLO.ASM")        # R: host -> CP/M
    print(sim.cmd("ASM HELLO"))   # run a CP/M command, capture its output
    sim.wfile("HELLO.PRN", "T")   # W: CP/M -> host
```

## Layout

| Path | What |
|------|------|
| `setup.sh` | create `simdrive/.venv` with `pexpect` (run once) |
| `SIMULATOR.md` | **full usage guide** — API, file transfer, debugging, toolchains |
| `simdrive/simdrive.py` | the `AltairSim` driver |
| `simdrive/vt100.py` | screen emulator for full-screen (editor) output |
| `simdrive/run` | run a script with the venv interpreter |
| `projects/project_template/` | starting point for a new project |
| `simdrive/examples/` | runnable `hello_asm` / `breakpoint` / `smoke_test` |
| `projects/notepad/` | a real project: builds NOTEPAD.COM (M80/L80) and runs a 46-assertion full-screen smoke test |
| `control.exp`, `boot_cpm.exp` | standalone `expect` scripts (boot / quit, boot CP/M) |
| `make_pdfs.sh` | render the Markdown docs to PDF |

## Highlights

- **File transfer via R / W** — the disk's `R`/`W` utilities talk to the SIMH
  pseudo device (host files relative to the sim's `cwd`); no editing the image.
- **Configurable ready prompt** — default regex matches `A>`, `A0>`, `B>`, `C15>`…
- **Not limited to 88-DCDD / 88-2SIO** — the boot device and controllers come
  from the project `.ini` (DSK, HDSK, FDC+, Tarbell, VersaFloppy II, …).
- **Debugging** — `^E` to `sim>`, breakpoints (exec / memory / opcode),
  `S`/`N`/`C` (step / step-over / continue), `REG` / `M` / `E` / history.
- **Full-screen programs** — `enable_dsr` answers the editor's terminal-size
  probe and `run_until_quiet` waits for the screen to settle, so screen editors
  can be driven and asserted on via `vt100.py` (see `projects/notepad/smoke_np.py`).

See **`SIMULATOR.md`** for the complete reference, including the known
shared-console limitation (and why there are separate `cont()` / `resume()`
methods) and how to drive full-screen programs.

## Creating a new project

```bash
cd altair8800-claude
cp -R projects/project_template projects/myproject
cp /path/to/bootable.DSK projects/myproject/CPM22-8MB-56K-SIM.DSK
# edit projects/myproject/CLAUDE.md and PROJECT.md, then write driver/test scripts there
```

## Working on a project

Each project lives in its own directory under `projects/` and carries its own
`CLAUDE.md`. **Launch Claude Code from the project directory**, not the repo
root, so that project's `CLAUDE.md` is loaded automatically and the relative
paths resolve:

```bash
cd altair8800-claude/projects/notepad
claude
```

From there, run project scripts with `../../simdrive/run myscript.py` so
`simdrive` is importable and the sim's `cwd` is your project directory:

```bash
../../simdrive/run build_np.py     # build
../../simdrive/run smoke_np.py     # test
```
