# [Project Name] — Project Notes

## Goal

_What this program does and why._

## Source files

| File | Purpose |
|------|---------|
| `MAIN.ASM` | _entry point_ |

## Toolchain

_Pick one — see SIMULATOR.md "Toolchains"._

- [ ] `ASM` + `LOAD` (single self-contained `.ASM`, `ORG 0100H`)
- [ ] `M80` + `L80` (multi-module / macros / libraries, `CSEG`, no `ORG 0100H`)

## Build steps

```text
R MAIN.ASM
ASM MAIN
LOAD MAIN
MAIN
```

## Ready prompt

This disk's CP/M prompt: `A0>` (override `prompt=` in the driver if different).

## Test status

_e.g._ `smoke_main 0/0`
