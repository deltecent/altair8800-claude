#!/usr/bin/env python3
"""Smoke test for NOTEPAD.COM on the real altair8800 simulator (simdrive port).

Boots NOTEPAD on a small file, renders the VT100 screen, drives keystrokes, and
checks the screen + save round-trips -- the same assertions as the cpm_sim
smoke_np.py, but driven through the real simulator.

Build first:  ../../simdrive/run build_np.py
Then run:     ../../simdrive/run smoke_np.py

Two simulator capabilities make full-screen driving work (see ../../SIMULATOR.md):
  * enable_dsr() answers the editor's ESC[6n terminal-size probe
  * run_until_quiet() waits for the screen to settle after each keystroke
A slow throttle (smoke.ini: 10K/1) widens the editor's per-character input
window enough for the DSR reply / multi-byte keys to arrive over the pty.
"""
import os
import sys
import io
import shutil

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "simdrive"))
from simdrive import AltairSim
from vt100 import VT100

TEMPLATE = os.path.join(HERE, "TEMPLATE.DSK")
DISK = os.path.join(HERE, "CPM22-8MB-56K-SIM.DSK")

PASS = [0]; FAIL = [0]
def check(label, cond):
    if cond: PASS[0] += 1
    else: FAIL[0] += 1; print(f"  FAIL {label}")

# Parse NOTEPAD.SYM so a test can read a guest global straight out of memory.
SYM = {}
_toks = open(os.path.join(HERE, "NOTEPAD.SYM")).read().replace("\t", " ").split()
for _i in range(0, len(_toks) - 1, 2):
    try: SYM[_toks[_i + 1]] = int(_toks[_i], 16)
    except ValueError: pass


class Editor:
    """Boot a fresh disk, launch NOTEPAD on a test file, drive it.

    One simulator is alive at a time; creating a new Editor quits the previous
    one (each attaches the same working disk image, so they can't overlap).
    """
    _last = None

    def __init__(self, content, args="", fname="TEST.TXT", term=(24, 80), quiet=0.3):
        if Editor._last is not None:
            Editor._last.s.quit()
            Editor._last = None
        shutil.copy(TEMPLATE, DISK)
        self.cap = io.StringIO()
        self.quiet = quiet
        # smoke.ini remaps WRU to 0x1C so the editor's ^E (end-of-line, 0x05)
        # reaches the guest instead of escaping the simulator to sim>.
        self.s = AltairSim("smoke.ini", cwd=HERE, logfile=self.cap, timeout=30,
                           wru=0x1c)
        # Track immediately so a failure during setup still gets cleaned up
        # (quit() returns to sim> and quits, force-killing if need be).
        Editor._last = self
        try:
            self.s.boot()
            self.s.rfile("NOTEPAD.COM")                  # binary R
            if fname and content is not None:
                self.s.put(fname, content, convert=False)  # raw bytes (already CRLF)
                self.s.rfile(fname)
            if term is not None:
                self.s.enable_dsr(term[0], term[1])
            self.cap.seek(0); self.cap.truncate(0)        # screen = NOTEPAD only
            cmd = "NOTEPAD" + (" " + fname if fname else "") + args
            self.s.send(cmd + "\r")
            self.s.run_until_quiet(quiet=quiet, timeout=25)
        except BaseException:
            self.s.quit()
            Editor._last = None
            raise

    def key(self, text, quiet=None):
        self.s.send(text)
        self.s.run_until_quiet(quiet=quiet or self.quiet, timeout=20)

    def screen(self, rows=24, cols=80):
        v = VT100(rows, cols); v.feed(self.cap.getvalue()); return v

    def mem(self, addr):
        """Read one guest byte (escapes to sim>; only use on a soon-discarded
        editor -- the ^E stops the editor and it is not resumed)."""
        return self.s.mem(addr, 1)[0]

    def diskfile(self, name, ext):
        """W the file out to the host and return its bytes (EOF padding stripped)."""
        self.s.wfile(f"{name}.{ext}", "T")
        with open(os.path.join(HERE, f"{name}.{ext}"), "rb") as f:
            return f.read().rstrip(b"\x1a")


def e_line(ed, n, rows=24, cols=80):
    return ed.screen(rows, cols).render().split("\n")[n].rstrip()


# VT100 escape sequences for the action keys.
LT, RT, UP, DN = "\x1b[D", "\x1b[C", "\x1b[A", "\x1b[B"
HOME, END, PGUP, PGDN = "\x1b[H", "\x1b[F", "\x1b[5~", "\x1b[6~"
BS, DELK, ESC, ENT = "\x08", "\x7f", "\x1b", "\r"


def main():
    content = (b"first line\r\nsecond line\r\nthird line\r\n"
               b"fourth line\r\nfifth line\r\n")

    # --- 1. boot + status line ---
    e = Editor(content)
    v = e.screen(); r = v.render()
    check("renders first line", "first line" in r)
    check("renders fifth line", "fifth line" in r)
    check("cursor at home (0,0)", (v.row, v.col) == (0, 0))
    scr = r.split("\n")
    check("dash separator present",
          len(scr[20].strip()) >= 70 and set(scr[20].strip()) == {"-"})
    check("row 21 shows editing keys",
          "^G" in scr[21] and "Insert Above" in scr[21] and "Insert Below" in scr[21]
          and "^D" in scr[21] and "^U" in scr[21])
    check("row 22 shows nav/file keys",
          "^X" in scr[22] and "^Q" in scr[22] and "^C" in scr[22] and "^R" in scr[22]
          and "Home" in scr[22] and "End" in scr[22])
    check("bottom row shows filename", "TEST.TXT" in scr[23])
    check("bottom row shows line/byte counts", "lines" in scr[23] and "bytes" in scr[23])
    # always-insert: a letter inserts (NOT a vi command)
    e.key("Z")
    check("letter inserts at cursor", "Zfirst line" in e.screen().render())
    # NEDIT geometry (last use of e -- mem() escapes to sim> and stops the editor)
    check("edit area shrank to 20 rows", e.mem(SYM["NEDIT"]) == 20)

    # read-only: [Read-Only] tag appears in the info line
    ero = Editor(content, args=" /R")
    check("read-only shows [Read-Only]",
          "[Read-Only]" in ero.screen().render().split("\n")[23])

    # ^L forces a redraw without disturbing the text
    el = Editor(b"alpha\r\nbeta\r\n")
    el.key("\x0c")
    check("^L redraw keeps text",
          "alpha" in el.screen().render() and "beta" in el.screen().render())

    # --- 3. ENTER splits the line ---
    e2 = Editor(content)
    e2.key(RT * 3)          # after "fir"
    e2.key(ENT)
    rows = [x.rstrip() for x in e2.screen().render().split("\n")]
    check("ENTER splits line (upper half)", rows[0] == "fir")
    check("ENTER splits line (lower half)", rows[1] == "st line")

    # --- 4. Backspace deletes LEFT; at BOL joins previous line ---
    eb = Editor(b"abc\r\ndef\r\n")
    eb.key(RT * 2); eb.key(BS)
    check("backspace deletes left", e_line(eb, 0) == "ac")
    eb2 = Editor(b"abc\r\ndef\r\n")
    eb2.key(DN); eb2.key(BS)
    check("backspace at BOL joins lines", e_line(eb2, 0) == "abcdef")
    eb2.key("\x18")         # ^X save & exit
    check("backspace-join saves clean CRLF",
          eb2.diskfile("TEST", "TXT") == b"abcdef\r\n")

    # --- 5. DEL also backspaces (deletes the char to the LEFT) ---
    ed = Editor(b"abc\r\ndef\r\n")
    ed.key(RT * 2); ed.key(DELK)
    check("DEL deletes left (backspace)", e_line(ed, 0) == "ac")

    # --- 5b. ^G deletes the char UNDER the cursor (forward); joins at EOL ---
    eg = Editor(b"abc\r\ndef\r\n")
    eg.key("\x07")
    check("^G deletes under cursor", e_line(eg, 0) == "bc")
    egj = Editor(b"abc\r\ndef\r\n")
    egj.key(END); egj.key("\x07")
    check("^G at EOL joins next line", e_line(egj, 0) == "abcdef")

    # --- 6. End-then-type appends PAST the last char (insert cursor) ---
    ee = Editor(b"cat\r\ndog\r\n")
    ee.key(END); ee.key("s")
    check("End+type appends at line end", e_line(ee, 0) == "cats")

    # --- 6b. ^O / ^E control shortcuts for start / end of line ---
    eo = Editor(b"hello\r\nworld\r\n")
    eo.key("\x05"); eo.key("!")
    check("^E to end of line", e_line(eo, 0) == "hello!")
    eo.key("\x0f"); eo.key("*")
    check("^O to start of line", e_line(eo, 0) == "*hello!")

    # --- 6c. Down/Up onto a shorter line land PAST its last char (append) ---
    edn = Editor(b"longer line\r\nhi\r\n")
    edn.key(END); edn.key(DN); edn.key("X")
    check("Down onto shorter line appends past last char", e_line(edn, 1) == "hiX")
    eup = Editor(b"ab\r\nlonger line\r\n")
    eup.key(DN); eup.key(END); eup.key(UP); eup.key("Z")
    check("Up onto shorter line appends past last char", e_line(eup, 0) == "abZ")

    # --- 7. ^A blank above, ^B below, ^D delete line, ^U undo ---
    ea = Editor(b"one\r\ntwo\r\nthree\r\n")
    ea.key(DN); ea.key("\x01")
    rows = [x.rstrip() for x in ea.screen().render().split("\n")]
    check("^A inserts blank line above", rows[0] == "one" and rows[1] == "" and rows[2] == "two")
    ea.key("\x15")
    rows = [x.rstrip() for x in ea.screen().render().split("\n")]
    check("^U undoes ^A", rows[0] == "one" and rows[1] == "two")

    eb3 = Editor(b"one\r\ntwo\r\nthree\r\n")
    eb3.key("\x02")
    rows = [x.rstrip() for x in eb3.screen().render().split("\n")]
    check("^B inserts blank line below", rows[0] == "one" and rows[1] == "" and rows[2] == "two")

    eat = Editor(b"one\r\ntwo\r\n")
    eat.key(DN); eat.key("\x01"); eat.key("X")
    rows = [x.rstrip() for x in eat.screen().render().split("\n")]
    check("^A puts cursor on the new line", rows[0] == "one" and rows[1] == "X" and rows[2] == "two")
    ebt = Editor(b"one\r\ntwo\r\n")
    ebt.key("\x02"); ebt.key("Y")
    rows = [x.rstrip() for x in ebt.screen().render().split("\n")]
    check("^B puts cursor on the new line", rows[0] == "one" and rows[1] == "Y" and rows[2] == "two")

    edl = Editor(b"one\r\ntwo\r\nthree\r\n")
    edl.key(DN); edl.key("\x04")
    rows = [x.rstrip() for x in edl.screen().render().split("\n")]
    check("^D deletes current line", rows[0] == "one" and rows[1] == "three")
    edl.key("\x15")
    rows = [x.rstrip() for x in edl.screen().render().split("\n")]
    check("^U undoes ^D", rows[0] == "one" and rows[1] == "two" and rows[2] == "three")

    # --- 8. ^X save & exit -> round-trip byte compare ---
    ex = Editor(b"hello\r\nworld\r\n")
    ex.key(END); ex.key("!"); ex.key("\x18")
    check("^X saves the edit (round-trip)",
          ex.diskfile("TEST", "TXT") == b"hello!\r\nworld\r\n")

    # --- 9. ^Q on a MODIFIED buffer prompts before discarding ---
    eq = Editor(b"keep\r\nme\r\n")
    eq.key(END); eq.key("XYZ"); eq.key("\x11")
    check("^Q on modified prompts first",
          "saving" in eq.screen().render().split("\n")[23].lower())
    eq.key("y")
    check("^Q + Y discards (file unchanged)",
          eq.diskfile("TEST", "TXT") == b"keep\r\nme\r\n")

    eqs = Editor(b"doc\r\n")
    eqs.key(END); eqs.key("!"); eqs.key("\x11"); eqs.key("s")
    check("^Q + S saves then quits",
          eqs.diskfile("TEST", "TXT") == b"doc!\r\n")

    eqc = Editor(b"clean\r\n")
    eqc.key("\x11")
    check("^Q on clean buffer quits immediately",
          "A0>" in eqc.screen().render().split("\n")[23])

    eqx = Editor(b"data\r\n")
    eqx.key(END); eqx.key("!"); eqx.key("\x11"); eqx.key("n")
    check("^Q cancel resumes editing", "data!" in eqx.screen().render())

    eqp = Editor(b"one\r\ntwo\r\nthree\r\n")
    eqp.key(DN); eqp.key("\x11")
    check("exit parks cursor on bottom row", eqp.screen().row == 23)

    # --- 10. blank rows below the text show nothing (no '~') ---
    et = Editor(b"only line\r\n")
    check("no ~ on blank lines", "~" not in et.screen().render())

    # --- 11. ^C / ^R page down / up on a long file ---
    big = b"".join(b"line %02d\r\n" % i for i in range(1, 60))
    ep = Editor(big)
    top0 = ep.screen().render().split("\n")[0].rstrip()
    ep.key("\x03")
    top1 = ep.screen().render().split("\n")[0].rstrip()
    check("^C pages down", top1 != top0 and top1.startswith("line"))
    ep.key("\x12")
    top2 = ep.screen().render().split("\n")[0].rstrip()
    check("^R pages up", top2 != top1)

    # --- 12. insert cursor on a TAB sits at the tab's FIRST cell ---
    etab = Editor(b"\tWORD1\tWORD2\r\n")
    etab.key(RT)
    etab.key("\x07" * 5)
    check("insert cursor on tab sits at tab start col", etab.screen().col == 8)
    etab.key("X")
    check("typed char advances cursor off tab", etab.screen().col == 9)
    etab.key("Y")
    check("second typed char advances cursor", etab.screen().col == 10)
    etab.key("\x18")
    check("tab-gap insert saves byte-exact",
          etab.diskfile("TEST", "TXT") == b"\tXY\tWORD2\r\n")

    print(f"\n{PASS[0]} passed, {FAIL[0]} failed")
    sys.exit(1 if FAIL[0] else 0)


if __name__ == "__main__":
    try:
        main()
    finally:
        # Whatever happened (pass, assertion exit, crash, ^C), make sure the
        # last simulator is returned to sim> and quit so none linger.
        if Editor._last is not None:
            try:
                Editor._last.s.quit()
            except Exception:
                pass
