"""Verify WM.ASM reassembles byte-exact to WM.COM via CP/M ASM + LOAD.

  ../../simdrive/run build.py

Assembles the disassembly under the name WMT (so the original WM.COM host file
is never touched), W's the result back, and diffs against WM.COM.
"""
import sys
sys.path.insert(0, "../../simdrive")
from simdrive import AltairSim

SRC = open("WM.ASM").read()
ORIG = open("WM.COM", "rb").read()

with AltairSim("altair8800.ini", cwd=".") as sim:
    sim.boot()
    sim.put("WMT.ASM", SRC)            # CRLF-normalized
    sim.rfile("WMT.ASM")
    asm = sim.cmd("ASM WMT", timeout=180)
    print(asm[-400:])
    # ASM reports e.g. "000H USE FACTOR" and error count lines
    sim.cmd("LOAD WMT", timeout=60)
    sim.wfile("WMT.COM")

new = open("WMT.COM", "rb").read()
print(f"\norig {len(ORIG)} bytes, built {len(new)} bytes")
if new == ORIG:
    print("BYTE-EXACT MATCH ✓")
    sys.exit(0)

# report first divergence
n = min(len(ORIG), len(new))
first = next((i for i in range(n) if ORIG[i] != new[i]), n)
addr = 0x100 + first
print(f"FIRST DIFF at file+{first} = {addr:04X}H")
lo = max(0, first - 4)
print("orig:", " ".join(f"{b:02X}" for b in ORIG[lo:first+8]))
print("new :", " ".join(f"{b:02X}" for b in new[lo:first+8]))
ndiff = sum(1 for i in range(n) if ORIG[i] != new[i])
print(f"total differing bytes: {ndiff} (of {n}); len match: {len(ORIG)==len(new)}")
sys.exit(1)
