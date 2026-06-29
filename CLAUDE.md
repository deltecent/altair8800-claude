# altair8800-claude

A CP/M debugging environment built on the **SIMH `altair8800` simulator**. The
`simdrive` driver spawns the real `altair8800` binary under a pty (via
`pexpect`) and drives it: boot CP/M, type at the console, set breakpoints,
single-step, inspect registers/memory, and move files between host and CP/M with
the **R** / **W** utilities — all through the simulator, no DSK-image surgery.

## Where to work

**Real work happens inside a project directory, not here at the root.** Each
project lives under `projects/` and carries its own `CLAUDE.md`. Launch Claude
Code from that directory so the project's guide loads and the relative paths
resolve:

```bash
cd projects/notepad
claude
```

From a project directory, run scripts with `../../simdrive/run script.py` — that
uses the bundled venv interpreter, keeps `simdrive` importable, and sets the
sim's `cwd` to the project.

## Layout

| Path | What |
|------|------|
| `simdrive/` | the shared driver (`simdrive.py`, `vt100.py`, `run`, `examples/`) — stays at the root |
| `projects/` | one directory per project; each has its own `CLAUDE.md` |
| `projects/project_template/` | starting point for a new project |
| `projects/notepad/` | a real project: builds NOTEPAD.COM (M80/L80) + 46-assertion full-screen smoke test |
| `SIMULATOR.md` | **full usage guide** — API, file transfer, debugging, toolchains |
| `README.md` | setup, quick start, creating a new project |
| `setup.sh` | create `simdrive/.venv` with `pexpect` (run once) |

## Conventions

- The `altair8800` binary must be on `PATH` (or set `SIM=/path/to/altair8800`).
- Projects reference the shared driver as `../../simdrive` and the guide as
  `../../SIMULATOR.md` (two levels up from `projects/<name>/`).
- New project: `cp -R projects/project_template projects/myproject`, drop in a
  bootable `CPM22-8MB-56K-SIM.DSK`, then edit its `CLAUDE.md` / `PROJECT.md`.

See `SIMULATOR.md` for the complete reference.
