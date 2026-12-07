"""VGUI textures for the mod: uncompressed RGBA VTFs + UnlitGeneric materials in mod/materials/vgui/solo
(used by tools/stackhud.py and tools/badgefizzle.py)."""
import os
import struct

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MATS = os.path.join(ROOT, "mod", "materials", "vgui", "solo")


def write_vtf_rgba(im, path):
    """uncompressed RGBA8888 VTF 7.2, one mip, with alpha (as tools/hubboards.py)"""
    w, h = im.size
    hdr = struct.pack("<4s2IIHHIHH4x3f4xfiBiBBH", b"VTF" + bytes(1), 7, 2, 80, w, h, 0x4 | 0x8 | 0x100 | 0x200 | 0x2000,
                      1, 0, 0.5, 0.5, 0.5, 1.0, 0, 1, -1, 0, 0, 1)
    with open(path, "wb") as f:
        f.write(hdr + bytes(80 - len(hdr)) + im.convert("RGBA").tobytes())


def material(name, im, translucent):
    """vgui/solo/<name>: the picture and its material"""
    os.makedirs(MATS, exist_ok=True)
    write_vtf_rgba(im, os.path.join(MATS, name + ".vtf"))
    vmt = ["UnlitGeneric", "{", '\t$basetexture "vgui/solo/%s"' % name, "\t$vertexcolor 1", "\t$vertexalpha 1"]
    if translucent:
        vmt.append("\t$translucent 1")
    vmt += ["\t$ignorez 1", "}", ""]
    with open(os.path.join(MATS, name + ".vmt"), "w", newline="") as f:
        f.write("\n".join(vmt))
