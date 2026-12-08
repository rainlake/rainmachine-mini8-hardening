#!/usr/bin/env python3
"""Print dynamic symbols of a 32-bit MIPS ELF that has no section headers (sstrip).

Usage: dynsyms.py {defined|undefined} FILE...
Reads PT_DYNAMIC from the program headers, then DT_SYMTAB / DT_STRTAB and the
symbol count from DT_MIPS_SYMTABNO (or DT_HASH nchain).
"""
import struct, sys

DT_NULL, DT_HASH, DT_STRTAB, DT_SYMTAB = 0, 4, 5, 6
DT_MIPS_SYMTABNO = 0x70000011

def syms(path):
    b = open(path, "rb").read()
    if b[:4] != b"\x7fELF" or b[4] != 1:
        raise SystemExit(f"{path}: not ELF32")
    e = ">" if b[5] == 2 else "<"
    phoff, = struct.unpack_from(e + "I", b, 28)
    phentsize, phnum = struct.unpack_from(e + "HH", b, 42)
    loads, dyn = [], None
    for i in range(phnum):
        p_type, p_off, p_vaddr, _, p_filesz, *_ = struct.unpack_from(e + "8I", b, phoff + i * phentsize)
        if p_type == 1: loads.append((p_vaddr, p_off, p_filesz))
        if p_type == 2: dyn = (p_off, p_filesz)
    def v2o(v):
        for va, off, sz in loads:
            if va <= v < va + sz: return v - va + off
        raise ValueError(hex(v))
    d = {}
    off, sz = dyn
    for i in range(0, sz, 8):
        tag, val = struct.unpack_from(e + "iI", b, off + i)
        if tag == DT_NULL: break
        d.setdefault(tag, val)
    n = d.get(DT_MIPS_SYMTABNO)
    if n is None and DT_HASH in d:
        n = struct.unpack_from(e + "I", b, v2o(d[DT_HASH]) + 4)[0]
    st, sy = v2o(d[DT_STRTAB]), v2o(d[DT_SYMTAB])
    for i in range(1, n):
        name, value, size, info, other, shndx = struct.unpack_from(e + "IIIBBH", b, sy + i * 16)
        end = b.index(b"\0", st + name)
        yield b[st + name:end].decode(), shndx != 0, info >> 4

mode = sys.argv[1]
out = set()
for f in sys.argv[2:]:
    for name, defined, bind in syms(f):
        if mode == "defined" and defined and bind in (1, 2): out.add(name)
        if mode == "undefined" and not defined and name: out.add(name)
print("\n".join(sorted(out)))
