"""Example: assemble and run a CP/M program, all through the simulator.

Flow: write HELLO.ASM on the host -> R it onto the disk -> ASM/LOAD -> run it
-> W the listing back to the host.  No DSK-image manipulation anywhere.

    ../run examples/hello_asm.py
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
    "MSG:\tDB\t'HELLO FROM SIMH ALTAIR8800$'\n"
    "\tEND\n"
)

work = prep_workdir("hello_asm")

with AltairSim("altair8800.ini", cwd=work) as sim:
    sim.boot()
    # put() writes the source CRLF-normalized — CP/M ASM loops forever on
    # LF-only files.  Then R copies it onto the disk.
    sim.put("HELLO.ASM", HELLO)
    sim.rfile("HELLO.ASM")            # host -> CP/M
    print(sim.cmd("ASM HELLO"))       # HELLO.ASM -> HELLO.HEX (+ .PRN)
    print(sim.cmd("LOAD HELLO"))      # HELLO.HEX -> HELLO.COM
    print(sim.cmd("HELLO"))           # run it -> prints the message
    sim.wfile("HELLO.PRN", "T")       # CP/M -> host (text)
    sim.wfile("HELLO.COM")            # CP/M -> host (.COM implies binary)

print("Artifacts written to:", work)
print(" ", sorted(f for f in os.listdir(work) if f.startswith("HELLO")))
