"""Find the vtable index of a virtual method in a 32-bit MSVC DLL, by RTTI class name + a string the
method references (push imm32 / mov reg, imm32 of the string's address).

usage: python -I pe_vtable.py <dll> <.?AVClass@@> "<string fragment>" [max_slots]
Read-only analysis of game binaries, used to locate engine entry points for the solo plugin.
"""
import struct
import sys


class PE:
    def __init__(self, path):
        self.data = open(path, "rb").read()
        d = self.data
        pe = struct.unpack_from("<I", d, 0x3C)[0]
        assert d[pe:pe + 4] == b"PE\0\0"
        nsec = struct.unpack_from("<H", d, pe + 6)[0]
        optsz = struct.unpack_from("<H", d, pe + 20)[0]
        opt = pe + 24
        assert struct.unpack_from("<H", d, opt)[0] == 0x10B, "not PE32"
        self.base = struct.unpack_from("<I", d, opt + 28)[0]
        self.secs = []
        s = opt + optsz
        for i in range(nsec):
            name = d[s:s + 8].rstrip(b"\0").decode()
            vsz, va, rsz, raw = struct.unpack_from("<IIII", d, s + 8)
            self.secs.append((name, va, vsz, raw, rsz))
            s += 40

    def va2off(self, va):
        rva = va - self.base
        for name, sva, vsz, raw, rsz in self.secs:
            if sva <= rva < sva + max(vsz, rsz):
                return raw + (rva - sva)
        return None

    def off2va(self, off):
        for name, sva, vsz, raw, rsz in self.secs:
            if raw <= off < raw + rsz:
                return self.base + sva + (off - raw)
        return None

    def u32(self, va):
        o = self.va2off(va)
        return None if o is None else struct.unpack_from("<I", self.data, o)[0]

    def find_all(self, needle):
        i = self.data.find(needle)
        while i >= 0:
            yield i
            i = self.data.find(needle, i + 1)


def main():
    path, cls, frag = sys.argv[1], sys.argv[2], sys.argv[3]
    max_slots = int(sys.argv[4]) if len(sys.argv) > 4 else 200
    pe = PE(path)
    # TypeDescriptor: { pVFTable, spare, name[] } -> name starts at +8
    td_off = pe.data.find(cls.encode() + b"\0")
    assert td_off > 0, "class not found"
    td_va = pe.off2va(td_off) - 8
    # CompleteObjectLocator: { sig, offset, cdOffset, pTypeDescriptor, pClassDescriptor }
    cols = []
    for off in pe.find_all(struct.pack("<I", td_va)):
        col_off = off - 12
        sig, o, cd = struct.unpack_from("<III", pe.data, col_off)
        if sig == 0 and o == 0:
            cols.append(pe.off2va(col_off))
    assert cols, "no primary COL"
    # vtable[-1] == &COL
    vtables = []
    for col in cols:
        for off in pe.find_all(struct.pack("<I", col)):
            vtables.append(pe.off2va(off) + 4)
    print("vtables:", [hex(v) for v in vtables])
    # string address
    s_off = pe.data.find(frag.encode())
    assert s_off > 0, "string not found"
    # walk back to string start
    while s_off > 0 and pe.data[s_off - 1] != 0:
        s_off -= 1
    s_va = pe.off2va(s_off)
    print("string @", hex(s_va), pe.data[s_off:s_off + 60])
    needle = struct.pack("<I", s_va)
    for vt in vtables:
        for i in range(max_slots):
            fn = pe.u32(vt + 4 * i)
            if fn is None or pe.va2off(fn) is None:
                break
            fo = pe.va2off(fn)
            body = pe.data[fo:fo + 400]
            # follow a leading jmp rel32 (incremental-link thunks)
            if body[:1] == b"\xE9":
                tgt = fn + 5 + struct.unpack_from("<i", body, 1)[0]
                fo = pe.va2off(tgt)
                body = pe.data[fo:fo + 400] if fo else b""
            # limit to the function itself: up to the first ret / ret imm16
            for k, b in enumerate(body):
                if b in (0xC3, 0xC2) and k > 0:
                    body = body[:k + 3]
                    break
            if needle in body:
                print("MATCH vtable %s index %d fn %s" % (hex(vt), i, hex(fn)))


if __name__ == "__main__":
    main()
