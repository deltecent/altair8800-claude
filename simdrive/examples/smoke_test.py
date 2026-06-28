"""Example: a smoke-test harness, SIMH-backed.

Mirrors the cpm_sim test pattern — boot a fresh disk, build + run a program,
assert on what it produced (console text, memory, and a W'd-out file) — but
everything goes through the real simulator.  Exits non-zero on any failure so
it composes with shell `&&` / CI.

    ../run examples/smoke_test.py
"""

import os
from _common import prep_workdir
from simdrive import AltairSim

PASS = [0]; FAIL = [0]
def check(label, cond):
    print(("  ok   " if cond else "  FAIL ") + label)
    (PASS if cond else FAIL)[0] += 1

HELLO = (
    "\tORG\t0100H\n"
    "\tMVI\tC,9\n"
    "\tLXI\tD,MSG\n"
    "\tCALL\t5\n"
    "\tRET\n"
    "MSG:\tDB\t'HELLO FROM SIMH ALTAIR8800$'\n"
    "\tEND\n"
)

work = prep_workdir("smoke")

with AltairSim("altair8800.ini", cwd=work) as sim:
    banner = sim.boot()
    check("CP/M booted", "CP/M" in banner)

    sim.put("HELLO.ASM", HELLO)        # CRLF-normalized source
    sim.rfile("HELLO.ASM")
    check("source is on disk", "HELLO" in sim.cmd("DIR HELLO.ASM"))

    asm = sim.cmd("ASM HELLO")
    check("ASM had no errors", "ERRORS" not in asm.upper() or "000H" in asm.upper())
    sim.cmd("LOAD HELLO")

    # 1) Console output
    run_out = sim.cmd("HELLO")
    check("program prints its message", "HELLO FROM SIMH ALTAIR8800" in run_out)

    # 2) Memory — first byte of the TPA image is the MVI C,9 opcode (0x0E)
    check("TPA opcode at 0100H is MVI C (0E)", sim.mem(0x0100, 1)[0] == 0x0E)

    # 3) Disk round-trip — W the listing back out and confirm it landed on host
    sim.wfile("HELLO.PRN", "T")
    prn = os.path.join(work, "HELLO.PRN")
    check("listing W'd back to host", os.path.exists(prn) and os.path.getsize(prn) > 0)

print(f"\n{PASS[0]} passed, {FAIL[0]} failed")
import sys
sys.exit(1 if FAIL[0] else 0)
