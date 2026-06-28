"""simdrive — drive the SIMH ``altair8800`` simulator like a debugger.

This is the SIMH-backed counterpart to the ``cpm_sim`` Python emulator's
``AltairSystem`` API.  Instead of emulating the 8080 in Python, it spawns the
real ``altair8800`` binary under a pty (via ``pexpect``) and drives it:

* boot CP/M and wait for the ready prompt
* ``send`` / ``expect`` / ``send_expect`` against the guest console
* escape to the ``sim>`` prompt with ^E to set breakpoints, single-step
  (``S``), step-over (``N``), continue (``C``), examine/deposit memory, dump
  registers (``REG``), and read instruction history
* move files between host and CP/M with the **R** and **W** utilities, which
  talk to the simulator's SIMH pseudo device — no DSK-image surgery

Nothing here is specific to one CP/M version or one disk controller.  The
ready prompt is a configurable regex (default matches ``A>``, ``A0>``, ``B>``,
``C15>`` …) and the boot device / controllers come from the project ``.ini``.

Requires ``pexpect`` (installed in ``simdrive/.venv``).  Run scripts with that
interpreter, e.g.::

    simdrive/.venv/bin/python myscript.py
"""

import os
import re
import shutil
import time

import pexpect


def default_sim():
    """Resolve the altair8800 binary to use.

    Order: the ``SIM`` environment variable, then ``altair8800`` found on
    ``PATH``, else the bare name ``"altair8800"`` (so the error message names
    it).  Pass ``sim=`` to ``AltairSim`` to override with a direct path.
    """
    return os.environ.get("SIM") or shutil.which("altair8800") or "altair8800"

# Matches a CP/M drive prompt: drive letter A-P, optional user number, '>'.
# Anchored to a line boundary so a bare "A>" inside program output (a TYPE of a
# source file, a directory listing) cannot be mistaken for the ready prompt.
DEFAULT_PROMPT = r"\r?\n[A-P][0-9]*>"

# The simulator's own command prompt, reached after ^E or any stop.
SIM_PROMPT = r"sim> "

# Parses a DDT-style register line, e.g.
#   C0Z1M0E1I1 A=00 B=007F D=DF06 H=EA0E S=EA37 P=FA6D NOP
_REG_RE = re.compile(
    r"C(?P<C>[01])Z(?P<Z>[01])M(?P<M>[01])E(?P<E>[01])I(?P<I>[01])\s+"
    r"A=(?P<A>[0-9A-Fa-f]{2})\s+B=(?P<B>[0-9A-Fa-f]{4})\s+"
    r"D=(?P<D>[0-9A-Fa-f]{4})\s+H=(?P<H>[0-9A-Fa-f]{4})\s+"
    r"S=(?P<S>[0-9A-Fa-f]{4})\s+P=(?P<P>[0-9A-Fa-f]{4})"
)

# Parses an EXAMINE line, e.g.  "100:\t21"  or  "0100:  21".
_EXAM_RE = re.compile(r"^\s*([0-9A-Fa-f]+):\s+([0-9A-Fa-f]{2})", re.MULTILINE)


def crlf(text):
    """Normalize text to CR/LF line endings — what CP/M tools (ASM, ED, M80)
    expect.  Host editors write LF-only; feeding LF-only source to ASM makes it
    loop forever.  Accepts str or bytes; returns the same type."""
    if isinstance(text, (bytes, bytearray)):
        return bytes(text).replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
    return text.replace("\r\n", "\n").replace("\n", "\r\n")


class SimError(RuntimeError):
    """Raised when the simulator does something unexpected (timeout, EOF)."""


class AltairSim:
    """A running ``altair8800`` simulator under pty control.

    Typical use::

        sim = AltairSim("altair8800.ini")   # spawns the binary with the ini
        sim.boot()                           # wait for the CP/M prompt
        sim.rfile("hello.asm")               # host -> CP/M via R
        print(sim.cmd("ASM HELLO"))          # run a command, get its output
        sim.wfile("HELLO.PRN", "T")          # CP/M -> host via W
        sim.quit()

    Or as a context manager (quits on exit)::

        with AltairSim("altair8800.ini") as sim:
            sim.boot()
            ...
    """

    def __init__(
        self,
        ini=None,
        *,
        sim=None,
        cwd=None,
        prompt=DEFAULT_PROMPT,
        sim_prompt=SIM_PROMPT,
        timeout=60,
        logfile=None,
        wru=0x05,
    ):
        """Spawn the simulator.

        ini       — simulator command file (``attach``/``boot`` etc.); passed as
                    the binary's sole argument.  Relative to *cwd*.
        sim       — path to the ``altair8800`` binary.  Default: ``$SIM`` if set,
                    else ``altair8800`` found on ``PATH`` (see ``default_sim``).
        cwd       — working directory the simulator runs in.  R/W transfer files
                    relative to this directory, so point it at your project dir.
                    Defaults to the directory containing *ini*, else os.getcwd().
        prompt    — regex (str) for the CP/M ready prompt.  Override for a
                    monitor / different OS.  See DEFAULT_PROMPT.
        timeout   — default seconds to wait in expect calls.
        logfile   — optional writable text stream; all console traffic is teed
                    to it (pass ``sys.stdout`` to watch live).
        wru       — the simulator's WRU (interrupt-to-``sim>``) character, as a
                    byte value.  Default 0x05 (^E).  If the guest program needs
                    ^E itself (e.g. an editor's end-of-line key), remap it with
                    ``set console wru=<hex>`` in the ini and pass the same value
                    here so ``to_sim``/breakpoints use the new char.
        """
        sim = sim or default_sim()
        # Resolve a bare name (e.g. "altair8800") against PATH so os.access works.
        if not os.path.isabs(sim) and os.sep not in sim:
            sim = shutil.which(sim) or sim
        if not os.access(sim, os.X_OK):
            raise SimError(
                f"altair8800 binary not found or not executable: {sim!r}. "
                "Put it on PATH, set SIM=/path/to/altair8800, or pass sim=...")
        if cwd is None:
            cwd = os.path.dirname(os.path.abspath(ini)) if ini else os.getcwd()

        self.sim_path = sim
        self.cwd = cwd
        self.prompt = prompt
        self.sim_prompt = sim_prompt
        self.timeout = timeout
        self._in_sim = False          # True when parked at the sim> prompt
        self.last_output = ""         # console text from the most recent call
        self._dsr = None              # (rows, cols) to answer DSR queries, or None
        self._dsr_tail = ""           # carry for an ESC[6n split across reads
        self._wru = chr(wru)          # WRU char to escape a running guest to sim>

        args = [os.path.basename(ini)] if ini else []
        self.child = pexpect.spawn(
            sim, args=args, cwd=cwd, encoding="latin-1", timeout=timeout,
            echo=False, dimensions=(24, 80),
        )
        if logfile is not None:
            self.child.logfile_read = logfile

    # ------------------------------------------------------------------ guest

    def boot(self, prompt=None, timeout=None):
        """Wait for the CP/M ready prompt after the ini's ``boot`` has run.

        Returns the boot banner text.  The simulator is left at the CP/M
        console (guest mode).
        """
        out = self._expect_guest(prompt, timeout)
        self._in_sim = False
        return out

    def send(self, text):
        """Send raw text to the guest console (no automatic carriage return).

        If currently parked at ``sim>`` (after a breakpoint / examine), this
        first resumes the guest and re-primes the console, so guest-facing calls
        (``cmd``, ``rfile``, ``wfile``, ``send_expect``) Just Work after a
        debugging detour.  To resume a mid-program stop without injecting input,
        call ``cont`` explicitly before sending.
        """
        if self._in_sim:
            self.resume()
        self.child.send(text)

    def expect(self, pattern, timeout=None):
        """Run until *pattern* (regex str) appears in console output.

        Returns the text up to and including the match.  Raises SimError on
        timeout/EOF.
        """
        idx = self._expect([pattern], timeout)
        self.last_output = self.child.before + self.child.after
        return self.last_output

    def send_expect(self, text, pattern=None, timeout=None):
        """Send *text* to the guest, then wait for *pattern* (default: prompt).

        The SIMH equivalent of cpm_sim's ``send_expect``.  Returns the console
        output produced up to the prompt/pattern.
        """
        self.send(text)
        return self.expect(pattern or self.prompt, timeout)

    def cmd(self, line, prompt=None, timeout=None):
        """Type a CP/M command line + CR, wait for the ready prompt, return output.

        Output includes whatever the command printed (the command echo is
        suppressed by the pty's ``echo=False``).
        """
        self.send(line + "\r")
        return self.expect(prompt or self.prompt, timeout)

    # ------------------------------------------------------------- full-screen

    def enable_dsr(self, rows, cols):
        """Answer the guest's terminal-size probe, emulating a (rows x cols) VT100.

        Full-screen CP/M programs (editors) discover the terminal size by homing
        the cursor to a huge position (``ESC[999;999H``) and then asking where it
        landed (``ESC[6n``, Device Status Report).  A real terminal clamps to its
        size and replies ``ESC[rows;colsR``.  Under a pty nothing answers, so the
        program hangs or mis-sizes.  Call this before launching such a program;
        ``run_until_quiet`` then watches for the query and sends the reply.
        """
        self._dsr = (rows, cols)

    def run_until_quiet(self, quiet=0.3, timeout=30):
        """Pump console output until it stays silent for *quiet* seconds.

        A full-screen program never returns to the ``A0>`` prompt, so there is no
        sentinel to ``expect``.  Instead this reads output until it settles — the
        program has finished redrawing and parked polling the keyboard (the poll
        produces no output).  If ``enable_dsr`` was called, any ``ESC[6n`` query
        seen in the stream is answered immediately.  Returns the new output.

        Tune *quiet* up if a redraw has internal pauses longer than the window
        (false "settled"); down to go faster once you know it's reliable.
        """
        deadline = time.time() + timeout
        out = []
        while True:
            try:
                data = self.child.read_nonblocking(size=4096, timeout=quiet)
            except pexpect.TIMEOUT:
                break                      # no output for `quiet`s -> settled
            except pexpect.EOF:
                break
            out.append(data)
            if self._dsr is not None and data:
                self._answer_dsr(data)
            if time.time() > deadline:
                break
        self.last_output = "".join(out)
        return self.last_output

    def _answer_dsr(self, data):
        """Reply ESC[rows;colsR to each ESC[6n in the stream (handles splits)."""
        buf = self._dsr_tail + data
        while "\x1b[6n" in buf:
            rows, cols = self._dsr
            self.child.send("\x1b[%d;%dR" % (rows, cols))
            buf = buf.split("\x1b[6n", 1)[1]
        self._dsr_tail = buf[-3:]          # keep a tail for ESC[6 | n across reads

    # ----------------------------------------------------------- file transfer

    def put(self, name, text, convert=True):
        """Write a host file into the sim's cwd, ready to ``rfile`` onto CP/M.

        Text is CRLF-normalized by default (``convert=False`` to write raw
        bytes, e.g. for binary).  Returns the host path written.
        """
        data = crlf(text) if convert else text
        mode = "wb" if isinstance(data, (bytes, bytearray)) else "w"
        path = os.path.join(self.cwd, name)
        with open(path, mode) as f:
            f.write(data)
        return path

    def rfile(self, spec, lower=False, timeout=None):
        """READ a host file into CP/M via the R utility (host -> guest).

        *spec* is whatever R accepts: ``hello.asm``, ``a:*.com``, ``src/x.mac``…
        ``lower=True`` adds the ``L`` flag (keep lower-case names).  Returns R's
        console output; raises SimError if R reports it could not open the file.
        """
        line = "R " + spec + (" L" if lower else "")
        out = self.cmd(line, timeout=timeout)
        if "annot" in out or "rror" in out or "not found" in out.lower():
            raise SimError(f"R failed for {spec!r}:\n{out}")
        return out

    def wfile(self, spec, mode=None, timeout=None):
        """WRITE a CP/M file out to the host via the W utility (guest -> host).

        *mode* is ``"B"`` (binary) or ``"T"`` (text); omit to let W default
        (``.COM/.REL/.DAT`` imply binary).  Returns W's console output.
        """
        line = "W " + spec + (" " + mode if mode else "")
        out = self.cmd(line, timeout=timeout)
        if "annot" in out or "not found" in out.lower():
            raise SimError(f"W failed for {spec!r}:\n{out}")
        return out

    # -------------------------------------------------------------- sim> layer

    def to_sim(self):
        """Escape to the ``sim>`` prompt (sends ^E if not already there).

        Returns the text the simulator printed on stop (includes the
        "Simulation stopped …" register line when coming from a running guest).
        """
        if self._in_sim:
            return ""
        self.child.send(self._wru)         # WRU (default ^E), drop to sim>
        self._expect([self.sim_prompt])
        self._in_sim = True
        self.last_output = self.child.before
        return self.last_output

    def sim(self, command, timeout=None):
        """Run one ``sim>`` command and return its output (stays in sim mode)."""
        self.to_sim()
        self.child.send(command + "\r")
        self._expect([self.sim_prompt], timeout)
        self.last_output = self.child.before
        return self.last_output

    def cont(self, timeout=None):
        """Continue the guest (``C``).  Returns ('prompt'|'break', output).

        Stops either at the CP/M ready prompt (program finished) or back at
        ``sim>`` (a breakpoint fired); the return tag says which.
        """
        self.to_sim()
        self.child.send("C\r")
        return self._wait_break(timeout)

    def resume(self, retries=10, settle=0.3, poll=1.5):
        """Continue the guest (``C``) and re-prime the console for input.

        When SIMH switches from its ``sim>`` prompt back to running the guest,
        it reconfigures the host terminal and flushes pending input — so the
        first keystroke(s) after a continue are dropped and CP/M's console read
        is left stalled.  We resend a bare CR (an empty CCP command line, which
        just reprints the prompt) until the ready prompt reappears, which both
        confirms the guest is live and re-syncs console input.

        Use this when the guest was interrupted while idle at the prompt and you
        intend to type next (typically followed by ``run_to_break``).  For
        resuming a *mid-program* stop to run on, use ``cont`` instead — it does
        not inject CRs that a running program might consume.

        Returns the console text once the prompt is back; raises SimError if the
        console never re-primes.
        """
        self.to_sim()
        self.child.send("C\r")
        for _ in range(retries):
            time.sleep(settle)
            self.child.send("\r")
            try:
                self._expect([self.prompt], timeout=poll)
            except SimError:
                continue
            self._in_sim = False
            self.last_output = self.child.before + self.child.after
            return self.last_output
        raise SimError("resume: console did not re-prime after continue")

    def run_to_break(self, line, timeout=None):
        """Type a guest command line + CR, then stop at the prompt OR a breakpoint.

        Use this (not ``cmd``) when a breakpoint may fire while the command
        runs: ``cmd`` waits only for the ready prompt and would hang at the
        ``sim>`` a breakpoint produces.  Returns ('prompt'|'break', output).
        """
        if self._in_sim:
            raise SimError("run_to_break: resume the guest first (cont/go)")
        self.child.send(line + "\r")
        return self._wait_break(timeout)

    def _wait_break(self, timeout=None):
        idx = self._expect([self.prompt, self.sim_prompt], timeout)
        self.last_output = self.child.before + self.child.after
        self._in_sim = idx == 1
        return ("break" if idx == 1 else "prompt"), self.last_output

    def go(self, addr, timeout=None):
        """Start execution at *addr* (``G addr``).  Returns like ``cont``."""
        self.to_sim()
        self.child.send("G %X\r" % addr)
        return self._wait_break(timeout)

    def step(self, n=1):
        """Single-step *n* instructions (``S``).  Returns parsed registers."""
        out = self.sim("S %d" % n if n != 1 else "S")
        return self._parse_regs(out)

    def next(self, n=1):
        """Step over *n* instructions (``N`` — runs a CALL to completion)."""
        out = self.sim("N %d" % n if n != 1 else "N")
        return self._parse_regs(out)

    # ------------------------------------------------------------ breakpoints

    def brk(self, addr, kind="e"):
        """Set a breakpoint.

        kind="e" execution (PC reaches addr), "m" memory access at addr,
        "i" instruction whose first opcode byte == addr.
        """
        flag = {"e": "", "m": "-m ", "i": "-i "}[kind]
        return self.sim("BREAK %s%X" % (flag, addr))

    def nobrk(self, addr=None, kind="e"):
        """Clear a breakpoint (or all of *kind* if addr is None)."""
        flag = {"e": "", "m": "-m ", "i": "-i "}[kind]
        return self.sim("NOBREAK %s%s" % (flag, ("%X" % addr) if addr is not None else ""))

    # ----------------------------------------------------------- introspection

    def regs(self):
        """Return the current 8080 registers as a dict via the ``REG`` command.

        Keys: flags C,Z,M,E,I (0/1) and A (8-bit), B/D/H (the BC/DE/HL pairs,
        16-bit), SP, PC.  All integers.
        """
        out = self.sim("REG")
        regs = self._parse_regs(out)
        if regs is None:
            raise SimError(f"could not parse REG output:\n{out}")
        return regs

    def examine(self, spec):
        """Run ``EXAMINE spec`` (a register name or address range) raw."""
        return self.sim("E " + spec)

    def mem(self, addr, n=1):
        """Read *n* bytes of memory starting at *addr*; returns a bytearray."""
        out = self.sim("E %X-%X" % (addr, addr + n - 1))
        by_addr = {int(a, 16): int(v, 16) for a, v in _EXAM_RE.findall(out)}
        return bytearray(by_addr.get(addr + i, 0) for i in range(n))

    def dump(self, addr, end=None):
        """Human-readable hex+ASCII dump via the ``M`` command.

        ``M addr`` dumps a line at addr; ``M addr-end`` dumps a range.  Returns
        the raw formatted text (for printing/logging — use ``mem`` to read bytes
        programmatically).
        """
        spec = "%X" % addr if end is None else "%X-%X" % (addr, end)
        return self.sim("M " + spec)

    def deposit(self, addr, val):
        """Write one byte *val* to memory at *addr* (``DEPOSIT``)."""
        return self.sim("D %X %X" % (addr, val & 0xFF))

    def enable_history(self, size=1024):
        """Turn on the CPU instruction history buffer (size clamped to >=16)."""
        return self.sim("SET CPU HISTORY=%d" % max(16, size))

    def history(self, n=16):
        """Return the last *n* executed instructions from ``SHOW CPU HISTORY``.

        Each entry is a dict with the parsed registers plus ``text`` (the raw
        ``CPU: …`` line).  Call ``enable_history`` first.
        """
        out = self.sim("SHOW CPU HISTORY=%d" % n)
        entries = []
        for line in out.splitlines():
            if "P=" not in line:
                continue
            regs = self._parse_regs(line)
            if regs is not None:
                regs["text"] = line.strip()
                entries.append(regs)
        return entries

    # ---------------------------------------------------------------- lifecycle

    def quit(self):
        """Quit the simulator cleanly (``Q`` at the sim> prompt)."""
        if self.child is None or not self.child.isalive():
            return
        try:
            self.to_sim()
            self.child.send("Q\r")
            self.child.expect(pexpect.EOF, timeout=5)
        except (pexpect.TIMEOUT, pexpect.EOF, SimError, OSError):
            pass
        finally:
            self.close()

    def close(self):
        """Force-terminate the simulator process."""
        if self.child is not None:
            try:
                self.child.close(force=True)
            except Exception:
                pass
            self.child = None

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.quit()

    # ------------------------------------------------------------------ helpers

    def _expect(self, patterns, timeout=None):
        """pexpect.expect wrapper translating TIMEOUT/EOF into SimError."""
        try:
            return self.child.expect(patterns, timeout=timeout or self.timeout)
        except pexpect.TIMEOUT:
            raise SimError(
                f"timeout waiting for {patterns!r}\n--- recent output ---\n"
                f"{self.child.before[-1500:]}"
            )
        except pexpect.EOF:
            raise SimError(
                f"simulator exited while waiting for {patterns!r}\n"
                f"--- recent output ---\n{self.child.before[-1500:]}"
            )

    def _expect_guest(self, prompt=None, timeout=None):
        self._expect([prompt or self.prompt], timeout)
        self.last_output = self.child.before + self.child.after
        return self.last_output

    @staticmethod
    def _parse_regs(text):
        m = _REG_RE.search(text)
        if not m:
            return None
        g = m.groupdict()
        return {
            "C": int(g["C"]), "Z": int(g["Z"]), "M": int(g["M"]),
            "E": int(g["E"]), "I": int(g["I"]),
            "A": int(g["A"], 16), "B": int(g["B"], 16), "D": int(g["D"], 16),
            "H": int(g["H"], 16), "SP": int(g["S"], 16), "PC": int(g["P"], 16),
        }
