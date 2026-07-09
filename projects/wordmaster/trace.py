#!/usr/bin/env python3
"""Recursive-descent trace of WM.COM to separate code from data.

Follows control flow from entry points, marking every byte that is reached as
an instruction.  Bytes never reached are data (strings, tables, buffers).
Reports the gaps so they can be classified in wm_map.py.

    ../../simdrive/run trace.py            # uses seeds in wm_map.SEEDS

Control-flow model (8080):
  JMP            -> target only
  Jcc            -> target + fallthrough
  CALL/Ccc       -> target + fallthrough (assume callee returns)
  RET/Rcc        -> Rcc falls through; RET stops
  RST n          -> low vector (ignored) + fallthrough
  PCHL           -> indirect, stops (dispatch tables seeded manually)
  HLT / undoc DB -> stops (undoc opcode means we walked into data)
"""
import disasm

ORG = disasm.ORG

STOP_AFTER = {0xC3}                      # JMP: no fallthrough
RET_OPS = {0xC9}                         # unconditional RET
INDIRECT_STOP = {0xE9, 0x76}            # PCHL, HLT
COND_JMP = {0xC2, 0xCA, 0xD2, 0xDA, 0xE2, 0xEA, 0xF2, 0xFA}
COND_CALL = {0xC4, 0xCC, 0xD4, 0xDC, 0xE4, 0xEC, 0xF4, 0xFC}
UNCOND_CALL = {0xCD}
UNCOND_JMP = {0xC3}
# everything in disasm.UNDOC stops the trace (data)


PRINTABLE = set(range(0x20, 0x7F)) | {0x0D, 0x0A, 0x09}


def inline_string(data, f, end):
    """If bytes at f look like a NUL-terminated printable run (the inline
    string that follows a CALL to an inline-string printer), return the
    address just past the NUL; else None."""
    if not (ORG <= f < end) or data[f - ORG] not in PRINTABLE:
        return None
    a = f
    nprint = 0
    while a < end and (a - f) < 256:
        b = data[a - ORG]
        if b == 0x00:
            return a + 1 if nprint >= 2 else None
        if b not in PRINTABLE:
            return None
        nprint += 1
        a += 1
    return None


def trace(data, seeds, end, inline_calls=None):
    """inline_calls: {target_addr: n} CALL helpers that consume n inline data
    bytes after the call site (e.g. 1FD0 = BDOS-call-with-inline-fn-byte).
    Control resumes at a+length+n; the n bytes are left as data."""
    inline_calls = inline_calls or {}
    visited = {}            # addr -> length
    pointers = set()        # in-image addrs loaded by LXI/LHLD/etc (data refs)
    bad = set()             # addrs where trace hit an undoc opcode (data)
    strings = {}            # start -> end_excl of detected inline strings
    work = list(seeds)
    def inimg(a):
        return ORG <= a < end
    while work:
        a = work.pop()
        if a in visited or not inimg(a):
            continue
        op = data[a - ORG]
        mn, length, kind = disasm.OPS[op]
        if kind == 'db':            # undocumented opcode -> data
            bad.add(a)
            continue
        if a + length > end:
            bad.add(a)
            continue
        visited[a] = length
        # collect data pointers from absolute-address operands that are NOT
        # control flow (LXI, LHLD, SHLD, LDA, STA)
        if kind in ('a16', 'd16') and op not in (UNCOND_JMP | COND_JMP |
                                                 COND_CALL | UNCOND_CALL):
            v = data[a + 1 - ORG] | (data[a + 2 - ORG] << 8)
            if inimg(v):
                pointers.add(v)
        # control flow
        if op in UNCOND_JMP:
            v = data[a + 1 - ORG] | (data[a + 2 - ORG] << 8)
            work.append(v)
        elif op in COND_JMP:
            v = data[a + 1 - ORG] | (data[a + 2 - ORG] << 8)
            work.append(v)
            work.append(a + length)
        elif op in UNCOND_CALL:
            v = data[a + 1 - ORG] | (data[a + 2 - ORG] << 8)
            work.append(v)
            n = inline_calls.get(v)
            if n is not None:
                work.append(a + length + n)  # skip n inline data bytes
                continue
            s = inline_string(data, a + length, end)
            if s is not None:
                strings[a + length] = s     # the inline string is data
                work.append(s)              # control resumes past the NUL
            else:
                work.append(a + length)
        elif op in COND_CALL:
            v = data[a + 1 - ORG] | (data[a + 2 - ORG] << 8)
            work.append(v)
            work.append(a + length + inline_calls.get(v, 0))
        elif op in RET_OPS or op in INDIRECT_STOP:
            pass                    # path ends
        else:
            work.append(a + length)
    return visited, pointers, bad, strings


def gaps(visited, end):
    """Return list of (start, end_excl) byte ranges not covered as code."""
    covered = bytearray(end - ORG)
    for a, ln in visited.items():
        for i in range(a, a + ln):
            covered[i - ORG] = 1
    out = []
    i = 0
    n = end - ORG
    while i < n:
        if covered[i]:
            i += 1
            continue
        j = i
        while j < n and not covered[j]:
            j += 1
        out.append((ORG + i, ORG + j))
        i = j
    return out


def build_regions(data, seeds, ptr_tables, kinds, names, inline_calls=None):
    """Auto-tile [ORG,end) into code/data regions from a control-flow trace.

    seeds       : initial entry addresses
    ptr_tables  : [(base, count)] word dispatch tables -> seed targets, mark 'ptrs'
    kinds       : {gap_start: kind} manual overrides ('bytes'/'words'/'ptrs'/'string')
    names       : {addr: label} region names
    Returns (regions, info) where regions = [(start, end, kind, name)].
    """
    end = ORG + len(data)
    allseeds = list(seeds)
    for base, count in ptr_tables:
        for i in range(count):
            a = base + 2 * i
            allseeds.append(data[a - ORG] | (data[a + 1 - ORG] << 8))
        kinds.setdefault(base, 'ptrs')
    visited, pointers, bad, strings = trace(data, allseeds, end, inline_calls)
    g = gaps(visited, end)
    gapset = {s: e for s, e in g}

    regions = []
    a = ORG
    gi = sorted(gapset)
    gidx = 0
    while a < end:
        if gidx < len(gi) and gi[gidx] == a:
            s = a
            e = gapset[s]
            if s in strings:
                kind = kinds.get(s, 'string')
            else:
                kind = kinds.get(s, 'bytes')
            regions.append((s, e, kind, names.get(s)))
            a = e
            gidx += 1
        else:
            # code runs until the next gap start (or end)
            nxt = gi[gidx] if gidx < len(gi) else end
            regions.append((a, nxt, 'code', names.get(a)))
            a = nxt
    info = dict(visited=visited, pointers=pointers, bad=bad,
               strings=strings, gaps=g)
    return regions, info


def main():
    import wm_map
    data = disasm.load_image()
    end = ORG + len(data)
    seeds = list(getattr(wm_map, 'SEEDS', [0x0100, 0x0103]))
    # seed handler addresses from word pointer tables (PCHL dispatch tables)
    for base, count in getattr(wm_map, 'PTR_TABLES', []):
        for i in range(count):
            a = base + 2 * i
            seeds.append(data[a - ORG] | (data[a + 1 - ORG] << 8))
    inline_calls = getattr(wm_map, 'INLINE_CALLS', {})
    visited, pointers, bad, strings = trace(data, seeds, end, inline_calls)
    g = gaps(visited, end)
    code_bytes = sum(visited.values())
    print(f"reached {len(visited)} instrs, {code_bytes} code bytes "
          f"({100*code_bytes/len(data):.1f}%)")
    print(f"inline strings auto-detected: {len(strings)}")
    print(f"data pointers loaded: {len(pointers)}; "
          f"undoc/bad hits: {len(bad)}")
    if bad:
        print("  bad@", " ".join(f"{a:04X}" for a in sorted(bad)[:30]))
    print(f"\n{len(g)} gaps (uncovered = candidate data):")
    for s, e in g:
        ln = e - s
        preview = data[s-ORG:min(e, s+30)-ORG]
        asc = ''.join(chr(b) if 32 <= b < 127 else '.' for b in preview)
        tag = ''
        if s in strings:
            tag = ' STR'
        elif s in pointers:
            tag = ' PTR'
        print(f"  {s:04X}..{e:04X} ({ln:4d}){tag:4}|{asc}|")


if __name__ == '__main__':
    main()
