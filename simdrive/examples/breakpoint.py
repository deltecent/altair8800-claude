"""Example: breakpoints, single-stepping, and register/memory inspection.

Builds the HELLO program, sets an execution breakpoint at its entry (0100H),
runs it, and walks a few instructions inspecting state — the SIMH equivalent of
cpm_sim's breakpoint-and-inspect debugging loop.

    ../run examples/breakpoint.py
"""

import os
from _common import prep_workdir
from simdrive import AltairSim

HELLO = (
    "\tORG\t0100H\n"
    "\tMVI\tC,9\n"
    "\tLXI\tD,MSG\n"
    "\tCALL\t5\n"
    "\tRET\n"
    "MSG:\tDB\t'HI$'\n"
    "\tEND\n"
)

work = prep_workdir("breakpoint")

with AltairSim("altair8800.ini", cwd=work) as sim:
    sim.boot()
    sim.put("HELLO.ASM", HELLO)        # CRLF-normalized
    sim.rfile("HELLO.ASM")
    sim.cmd("ASM HELLO")
    sim.cmd("LOAD HELLO")

    # Break at the TPA entry, then launch the program from the prompt.
    sim.enable_history(64)
    sim.brk(0x0100, "e")                     # escapes to sim>, sets BP
    sim.resume()                             # guest resumes idle-polling the console
    why, _ = sim.run_to_break("HELLO")       # type HELLO; CCP jumps to 0100H -> BP fires
    assert why == "break", f"expected breakpoint, got {why}"

    regs = sim.regs()
    print("Stopped. PC=%04X  A=%02X  SP=%04X  flags Z=%d C=%d"
          % (regs["PC"], regs["A"], regs["SP"], regs["Z"], regs["C"]))

    print("Memory at 0100H:")
    print(sim.dump(0x0100, 0x010F))

    print("Single-stepping 3 instructions:")
    for _ in range(3):
        r = sim.step()
        print("  PC=%04X  C=%02X  (C reg holds BDOS function)" % (r["PC"], r["B"] & 0xFF))

    print("\nLast 5 instructions from history:")
    for h in sim.history(5):
        print("  ", h["text"])

    sim.nobrk(0x0100, "e")
    sim.cont()                              # let it finish
