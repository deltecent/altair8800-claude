#!/usr/bin/env python3
"""8080 disassembler/annotator for WM.COM -> CP/M ASM-compatible source.

Design goals:
  * Byte-exact: re-assembling the emitted .ASM under CP/M ASM+LOAD must
    reproduce WM.COM exactly.  ORG 0100H, absolute addressing.
  * Annotatable: a region map carves the image into code / data blocks; a
    label map and comment maps add meaning (phase 2).  Engine here, data in
    wm_map.py.

Usage:
    ../../simdrive/run disasm.py            # writes WMT.ASM (LF working copy)

WMT.ASM is the working source (LF line endings, gitignored).  build.py reads it,
writes the canonical CRLF src/WM.ASM to the host, and verifies it assembles
byte-exact; src/WM.ASM is the committed file and is always kept in sync with
src/WM.PRN.
"""
import os
import re

IMAGE = "src/WM.COM"
ORG = 0x0100
OUT = "WMT.ASM"

# ---------------------------------------------------------------------------
# 8080 opcode table.  Each entry: (mnemonic_template, length, kind)
#   kind: '' none | 'd8' byte imm | 'd16' word imm | 'a16' address operand
# The template uses {0} for the operand text.
# ---------------------------------------------------------------------------
R = ['B', 'C', 'D', 'E', 'H', 'L', 'M', 'A']
RP = ['B', 'D', 'H', 'SP']
RPP = ['B', 'D', 'H', 'PSW']

OPS = {}

def _set(op, mn, length, kind=''):
    OPS[op] = (mn, length, kind)

_set(0x00, 'NOP', 1)
# Undocumented opcodes do NOT round-trip through CP/M ASM (it re-encodes the
# documented form), so emit them verbatim as DB to stay byte-exact.
UNDOC = (0x08, 0x10, 0x18, 0x20, 0x28, 0x30, 0x38, 0xCB, 0xD9, 0xDD, 0xED, 0xFD)

# LXI rp,d16
for i, rp in enumerate(RP):
    _set(0x01 | (i << 4), f'LXI\t{rp},{{0}}', 3, 'd16')
# DAD rp
for i, rp in enumerate(RP):
    _set(0x09 | (i << 4), f'DAD\t{rp}', 1)
# INX / DCX
for i, rp in enumerate(RP):
    _set(0x03 | (i << 4), f'INX\t{rp}', 1)
    _set(0x0B | (i << 4), f'DCX\t{rp}', 1)
# STAX/LDAX B,D
_set(0x02, 'STAX\tB', 1); _set(0x12, 'STAX\tD', 1)
_set(0x0A, 'LDAX\tB', 1); _set(0x1A, 'LDAX\tD', 1)
# INR / DCR / MVI for each reg
for i, r in enumerate(R):
    _set(0x04 | (i << 3), f'INR\t{r}', 1)
    _set(0x05 | (i << 3), f'DCR\t{r}', 1)
    _set(0x06 | (i << 3), f'MVI\t{r},{{0}}', 2, 'd8')
# rotates / misc accumulator ops
_set(0x07, 'RLC', 1); _set(0x0F, 'RRC', 1)
_set(0x17, 'RAL', 1); _set(0x1F, 'RAR', 1)
_set(0x27, 'DAA', 1); _set(0x2F, 'CMA', 1)
_set(0x37, 'STC', 1); _set(0x3F, 'CMC', 1)
# direct load/store
_set(0x22, 'SHLD\t{0}', 3, 'a16'); _set(0x2A, 'LHLD\t{0}', 3, 'a16')
_set(0x32, 'STA\t{0}', 3, 'a16');  _set(0x3A, 'LDA\t{0}', 3, 'a16')
# MOV r,r (0x40-0x7F) with HLT at 0x76
for d in range(8):
    for s in range(8):
        op = 0x40 | (d << 3) | s
        if op == 0x76:
            _set(0x76, 'HLT', 1)
        else:
            _set(op, f'MOV\t{R[d]},{R[s]}', 1)
# ALU reg (0x80-0xBF)
ALU = ['ADD', 'ADC', 'SUB', 'SBB', 'ANA', 'XRA', 'ORA', 'CMP']
for a, mn in enumerate(ALU):
    for s, r in enumerate(R):
        _set(0x80 | (a << 3) | s, f'{mn}\t{r}', 1)
# ALU immediate
for a, (mn, op) in enumerate(zip(
        ['ADI', 'ACI', 'SUI', 'SBI', 'ANI', 'XRI', 'ORI', 'CPI'],
        [0xC6, 0xCE, 0xD6, 0xDE, 0xE6, 0xEE, 0xF6, 0xFE])):
    _set(op, f'{mn}\t{{0}}', 2, 'd8')
# returns
for cc, op in [('RNZ',0xC0),('RZ',0xC8),('RNC',0xD0),('RC',0xD8),
               ('RPO',0xE0),('RPE',0xE8),('RP',0xF0),('RM',0xF8)]:
    _set(op, cc, 1)
_set(0xC9, 'RET', 1)
# POP / PUSH
for i, rp in enumerate(RPP):
    _set(0xC1 | (i << 4), f'POP\t{rp}', 1)
    _set(0xC5 | (i << 4), f'PUSH\t{rp}', 1)
# jumps
for cc, op in [('JNZ',0xC2),('JZ',0xCA),('JNC',0xD2),('JC',0xDA),
               ('JPO',0xE2),('JPE',0xEA),('JP',0xF2),('JM',0xFA)]:
    _set(op, f'{cc}\t{{0}}', 3, 'a16')
_set(0xC3, 'JMP\t{0}', 3, 'a16')
# calls
for cc, op in [('CNZ',0xC4),('CZ',0xCC),('CNC',0xD4),('CC',0xDC),
               ('CPO',0xE4),('CPE',0xEC),('CP',0xF4),('CM',0xFC)]:
    _set(op, f'{cc}\t{{0}}', 3, 'a16')
_set(0xCD, 'CALL\t{0}', 3, 'a16')
# RST
for n in range(8):
    _set(0xC7 | (n << 3), f'RST\t{n}', 1)
# IN/OUT
_set(0xDB, 'IN\t{0}', 2, 'd8'); _set(0xD3, 'OUT\t{0}', 2, 'd8')
# control & exchange
_set(0xE3, 'XTHL', 1); _set(0xE9, 'PCHL', 1); _set(0xEB, 'XCHG', 1)
_set(0xF9, 'SPHL', 1); _set(0xF3, 'DI', 1); _set(0xFB, 'EI', 1)

# Undocumented opcodes -> raw DB (kind 'db'), so they reassemble byte-exact.
for op in UNDOC:
    _set(op, 'DB', 1, 'db')

assert len(OPS) == 256, f"opcode table incomplete: {len(OPS)}"


# ---------------------------------------------------------------------------
def load_image():
    with open(IMAGE, 'rb') as f:
        return f.read()


def num(v):
    """Format a value as CP/M ASM hex (leading 0 if starts with a-f)."""
    h = f'{v:X}'
    if h[0] in 'ABCDEF':
        h = '0' + h
    return h + 'H'


class Disassembler:
    # Opcodes whose 8-bit immediate is treated as a console character: MVI A,d8
    # and CPI d8.  These are where character codes load/compare; counts, masks
    # and arithmetic immediates live in other opcodes and stay numeric.
    CHAR_OPS = frozenset({0x3E, 0xFE})

    def __init__(self, data, regions, labels, line_comments, block_comments,
                 force_numeric, char_equs=None, label_descs=None):
        self.data = data
        self.org = ORG
        self.end = ORG + len(data)
        self.regions = sorted(regions)          # (start, end, kind, name)
        self.labels = dict(labels)              # addr -> name (overrides)
        self.line_comments = line_comments      # addr -> str (end-of-line)
        self.block_comments = block_comments    # addr -> str (block, before)
        self.label_descs = dict(label_descs or {})  # addr -> one-line description
        self.local_descs = {}                   # internal Lxxxx addr -> block note
        self.force_numeric = set(force_numeric) # instr-addr -> keep operand numeric
        self.char_equs = dict(char_equs or {})  # byte value -> control-char EQU name
        self.used_char_equs = set()             # char EQU values actually emitted
        self.referenced = {}                    # addr -> auto label name
        self.instr_starts = set()               # addrs that begin an emitted line

    def _d8_text(self, a, op, val):
        """Render an 8-bit immediate.  For MVI A / CPI a console character becomes
        a named control-char EQU (CR/LF/ESC/...) or a 'c' literal; counts, masks
        and anything in FORCE_NUMERIC stay numeric.  Always byte-exact: 'c'
        assembles to ord(c) and the EQU to its value."""
        if a not in self.force_numeric and op in self.CHAR_OPS:
            nm = self.char_equs.get(val)
            if nm:
                self.used_char_equs.add(val)
                return nm
            if 0x20 <= val <= 0x7E and val != 0x27:   # printable, excluding quote
                return "'" + chr(val) + "'"
        return num(val)

    def byte(self, a):
        return self.data[a - self.org]

    def word(self, a):
        return self.byte(a) | (self.byte(a + 1) << 8)

    def in_image(self, a):
        return self.org <= a < self.end

    def label_for(self, a):
        if a in self.labels:
            return self.labels[a]
        if a in self.referenced:
            return self.referenced[a]
        return None

    # -- pass 1: walk regions, decode, collect referenced addresses ----------
    def scan(self):
        self.lines = []     # (addr, label, text, comment, is_start)
        for (start, end, kind, name) in self.regions:
            if name:
                self.labels.setdefault(start, name)
            a = start
            if kind == 'code':
                while a < end:
                    op = self.byte(a)
                    length = OPS[op][1]
                    if a + length > end:
                        # instruction would overrun the region/image -> emit
                        # the stray tail bytes so boundaries stay exact.
                        self._bytes(a, end)
                        break
                    prev = a
                    a = self._decode(a)
                    if a <= prev:    # guard: every decode must advance
                        raise RuntimeError(
                            f'scan stalled at {prev:04X}H (decode made no '
                            f'progress) — region/opcode-table bug')
            elif kind == 'bytes':
                self._bytes(start, end)
            elif kind == 'string':
                self._string(start, end)
            elif kind in ('words', 'ptrs'):
                self._words(start, end, kind == 'ptrs')
            else:
                raise ValueError(f'unknown kind {kind}')

    def _ref(self, a):
        """Register an in-image address as referenced; assign auto label."""
        if self.in_image(a) and a not in self.labels and a not in self.referenced:
            self.referenced[a] = f'L{a:04X}'

    def _decode(self, a):
        op = self.byte(a)
        mn, length, kind = OPS[op]
        self.instr_starts.add(a)
        if kind == 'db':
            # undocumented opcode -> raw byte
            self.lines.append(['bytes', a, a + 1])
            return a + 1
        operand_text = ''
        if kind == 'd8':
            operand_text = self._d8_text(a, op, self.byte(a + 1))
        elif kind == 'd16':
            v = self.word(a + 1)
            if a not in self.force_numeric and self.in_image(v):
                self._ref(v)
                operand_text = ('@@' , v)   # placeholder resolved in pass 2
            else:
                operand_text = num(v)
        elif kind == 'a16':
            v = self.word(a + 1)
            if a not in self.force_numeric and self.in_image(v):
                self._ref(v)
                operand_text = ('@@', v)
            else:
                operand_text = num(v)
        text = mn.format(operand_text if not isinstance(operand_text, tuple)
                         else '\x00')  # temp; fixed in pass 2
        self.lines.append(['code', a, mn, operand_text, length])
        return a + length

    def _bytes(self, start, end):
        self.lines.append(['bytes', start, end])

    def _string(self, start, end):
        self.lines.append(['string', start, end])

    def _words(self, start, end, ptrs):
        a = start
        while a + 1 < end + 1 and a + 2 <= end:
            v = self.word(a)
            if ptrs and self.in_image(v):
                self._ref(v)
            a += 2
        self.lines.append(['words' if not ptrs else 'ptrs', start, end])

    # -- pass 2: emit text ---------------------------------------------------
    def emit(self):
        out = []
        out.append('; WordMaster 5.55A  (MicroPro, 1978)  -- disassembly of WM.COM')
        out.append('; Reassembles byte-exact under CP/M ASM + LOAD.')
        out.append('')
        out.append('\tORG\t0100H')
        out.append('')

        self.placed_labels = set()   # addrs where a LABEL: was actually written
        body = []
        placed = set()
        for ln in self.lines:
            kind = ln[0]
            if kind == 'code':
                _, a, mn, operand, length = ln
                self._emit_label(body, a)
                placed.add(a)
                if isinstance(operand, tuple):
                    lab = self.label_for(operand[1])
                    optext = lab if lab else num(operand[1])
                    text = mn.format(optext)
                else:
                    text = mn.format(operand) if '{0}' in mn else mn
                cmt = self.line_comments.get(a)
                line = '\t' + text
                if cmt:
                    line = f'{line}\t;{cmt}'
                body.append(line)
            elif kind == 'bytes':
                self._emit_bytes(body, ln[1], ln[2], placed)
            elif kind == 'string':
                self._emit_string(body, ln[1], ln[2], placed)
            elif kind in ('words', 'ptrs'):
                self._emit_words(body, ln[1], ln[2], kind == 'ptrs', placed)

        # any referenced/explicit label that never got a LABEL: -> EQU
        all_labels = {**self.referenced, **self.labels}
        # Guard: CP/M ASM symbols are [A-Z?@][A-Z0-9?@$]* (case-insensitive).
        # An invalid char (e.g. '_') is silently mis-parsed, so a reference
        # resolves to 0 and the build is no longer byte-exact.  Fail loudly.
        for a, nm in all_labels.items():
            if not re.fullmatch(r'[A-Za-z?@][A-Za-z0-9?@$]*', nm):
                raise ValueError(
                    f'label {nm!r} at {num(a)} is not a valid CP/M ASM symbol '
                    f'(allowed: letters, digits, ? @ $; no underscore)')
        unplaced = [(nm, a) for a, nm in sorted(all_labels.items())
                    if a not in self.placed_labels]
        equs = [f'{nm}\tEQU\t{num(a)}' for nm, a in unplaced]

        # ASCII control-character constants, emitted only when actually used.
        char_equs = [f'{nm}\tEQU\t{num(v)}'
                     for v, nm in sorted(self.char_equs.items())
                     if v in self.used_char_equs]

        out.extend(char_equs)
        out.extend(equs)
        if equs or char_equs:
            out.append('')
        out.extend(body)
        out.append('')
        out.append('\tEND')
        return '\n'.join(out) + '\n'

    def instr_starts_placed(self, placed):
        return placed

    def _emit_label(self, body, a):
        lab = self.label_for(a)
        bc = self.block_comments.get(a)
        if bc:
            body.append('')
            for cl in bc.split('\n'):
                body.append(f';{cl}' if cl and not cl.startswith(';') else cl)
        elif lab and a in self.label_descs:
            # one-line "what this routine/variable does" comment, drawn from the
            # LABELS inline comment in wm_map.py (full write-ups use BLOCK_COMMENTS)
            body.append('')
            body.append(f';{self.label_descs[a]}')
        elif lab and a in self.local_descs:
            # one-line note on what the block after an internal (Lxxxx) label does
            body.append(f';{self.local_descs[a]}')
        if lab:
            body.append(f'{lab}:')
            self.placed_labels.add(a)

    def _emit_bytes(self, body, start, end, placed):
        a = start
        while a < end:
            self._emit_label(body, a)
            line_start = a          # start of THIS DB line, not the region
            row = []
            asc = []
            cnt = 0
            while a < end and cnt < 16:
                if a != line_start and self.label_for(a):
                    break  # next label starts a fresh DB line
                b = self.byte(a)
                row.append(num(b))
                asc.append(chr(b) if 32 <= b < 127 else '.')
                placed.add(a)
                a += 1
                cnt += 1
            if a == line_start:  # guard: a DB line that consumed nothing would
                raise RuntimeError(  # spin forever (interior-label bug)
                    f'_emit_bytes stalled at {a:04X}H — label inside a DB '
                    f'region with no progress')
            body.append('\tDB\t' + ','.join(row) + '\t;' + ''.join(asc))

    def _emit_string(self, body, start, end, placed):
        """Emit printable runs as quoted strings, non-printables as numbers."""
        self._emit_label(body, start)
        parts = []
        cur = []
        a = start
        while a < end:
            b = self.byte(a)
            placed.add(a)
            if 32 <= b < 127 and b != ord("'"):
                cur.append(chr(b))
            else:
                if cur:
                    parts.append("'" + ''.join(cur) + "'")
                    cur = []
                parts.append(num(b))
            a += 1
        if cur:
            parts.append("'" + ''.join(cur) + "'")
        # chunk into lines of reasonable length
        line = []
        ll = 0
        for p in parts:
            if ll + len(p) + 1 > 50 and line:
                body.append('\tDB\t' + ','.join(line))
                line = []
                ll = 0
            line.append(p)
            ll += len(p) + 1
        if line:
            body.append('\tDB\t' + ','.join(line))

    def _emit_words(self, body, start, end, ptrs, placed):
        a = start
        while a + 1 < end:
            self._emit_label(body, a)
            v = self.word(a)
            placed.add(a); placed.add(a + 1)
            if ptrs and self.in_image(v):
                lab = self.label_for(v) or num(v)
                txt = lab
            else:
                txt = num(v)
            cmt = self.line_comments.get(a)
            line = '\tDW\t' + txt
            if cmt:
                line += '\t;' + cmt
            body.append(line)
            a += 2


def main():
    import wm_map
    data = load_image()
    d = Disassembler(data, wm_map.REGIONS, wm_map.LABELS,
                     wm_map.LINE_COMMENTS, wm_map.BLOCK_COMMENTS,
                     wm_map.FORCE_NUMERIC, getattr(wm_map, 'CHAR_EQUS', {}),
                     getattr(wm_map, 'LABEL_DESCS', {}))
    d.local_descs = getattr(wm_map, 'LOCAL_DESCS', {})
    d.scan()
    src = d.emit()
    with open(OUT, 'w') as f:
        f.write(src)
    print(f'wrote {OUT}: {len(src)} bytes, {src.count(chr(10))} lines')
    print(f'image {hex(ORG)}..{hex(ORG + len(data))} ({len(data)} bytes)')
    print(f'referenced auto-labels: {len(d.referenced)}')


if __name__ == '__main__':
    main()
