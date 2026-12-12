// Brush entity floor data, built natively from a map's BSP: the same output as tools/brushfloors.py, for maps that ship
// without a solo/maps/<map>.nut (Workshop maps). The plugin writes it as a script file the mod's entfloor.nut includes.
//
// It reads the BSP and the static props' collision (.phy) from the game's folders and VPKs itself (no engine calls), so
// tools/floorgen.cpp builds the same code into a command line tool that is checked byte for byte against the Python
// output of every official map (tools/floorcheck.ps1). Change both together: brushfloors.py stays the reference.
//
// Not supported: LZMA-compressed lumps (console builds; a PC map has none) - the map then gets no data and the mod falls
// back to entity boxes, as before. A compressed static prop lump only drops the prop walls.
#pragma once
#include <windows.h>
#include <algorithm>
#include <array>
#include <cstdarg>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <map>
#include <memory>
#include <set>
#include <string>
#include <vector>

namespace solo_floors {

struct Fail { const char* what; };   // a read past the end, an unexpected format

// ---------------------------------------------------------------- files
static std::wstring Wide(const std::string& s) {
    int n = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, nullptr, 0);
    std::wstring w(n > 0 ? n - 1 : 0, L'\0');
    if (n > 1) MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, &w[0], n);
    return w;
}
static bool ReadWhole(const std::string& path, std::vector<uint8_t>& out) {
    HANDLE h = CreateFileW(Wide(path).c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING, 0, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;
    LARGE_INTEGER sz;
    bool ok = GetFileSizeEx(h, &sz) && sz.QuadPart < (1LL << 31);
    if (ok) {
        out.resize((size_t)sz.QuadPart);
        DWORD got = 0;
        ok = out.empty() || (ReadFile(h, out.data(), (DWORD)out.size(), &got, nullptr) && got == out.size());
    }
    CloseHandle(h);
    return ok;
}
static bool ReadPart(const std::string& path, uint64_t ofs, uint32_t len, std::vector<uint8_t>& out) {
    HANDLE h = CreateFileW(Wide(path).c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING, 0, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;
    LARGE_INTEGER p; p.QuadPart = (LONGLONG)ofs;
    out.resize(len);
    DWORD got = 0;
    bool ok = SetFilePointerEx(h, p, nullptr, FILE_BEGIN) && (len == 0 || (ReadFile(h, out.data(), len, &got, nullptr) && got == len));
    CloseHandle(h);
    return ok;
}
static bool IsFile(const std::string& path) {
    DWORD a = GetFileAttributesW(Wide(path).c_str());
    return a != INVALID_FILE_ATTRIBUTES && !(a & FILE_ATTRIBUTE_DIRECTORY);
}
static std::string Lower(std::string s) { for (char& c : s) if (c >= 'A' && c <= 'Z') c = (char)(c - 'A' + 'a'); return s; }

// bounds-checked little-endian reads (Python's struct.error)
template <class T> static T Get(const std::vector<uint8_t>& d, size_t at) {
    if (at > d.size() || d.size() - at < sizeof(T)) throw Fail{ "read past the end" };
    T v; memcpy(&v, d.data() + at, sizeof(T)); return v;
}

// ---------------------------------------------------------------- VPK (v1 / v2 directory)
struct VpkEntry { uint16_t archive; uint32_t offset, length; std::vector<uint8_t> preload; };
struct Vpk {
    std::string dirPath, prefix;
    size_t dataBase = 0;
    std::map<std::string, VpkEntry> entries;   // "path/name.ext", lower case
    bool Load(const std::string& path) {
        dirPath = path; prefix = path.substr(0, path.size() - 8);   // "..._dir.vpk" -> "..."
        std::vector<uint8_t> raw;
        if (!ReadWhole(path, raw)) return false;
        try {
            if (Get<uint32_t>(raw, 0) != 0x55AA1234) return false;
            const uint32_t ver = Get<uint32_t>(raw, 4), tree = Get<uint32_t>(raw, 8);
            const size_t header = ver == 1 ? 12 : ver == 2 ? 28 : 0;
            if (!header) return false;
            dataBase = header + tree;
            size_t pos = header;
            auto cstr = [&]() {
                size_t e = pos;
                while (e < raw.size() && raw[e]) e++;
                if (e >= raw.size()) throw Fail{ "vpk string" };
                std::string s(reinterpret_cast<const char*>(raw.data() + pos), e - pos);
                pos = e + 1;
                return s;
            };
            for (;;) {
                std::string ext = cstr();
                if (ext.empty()) break;
                for (;;) {
                    std::string dir = cstr();
                    if (dir.empty()) break;
                    for (;;) {
                        std::string name = cstr();
                        if (name.empty()) break;
                        VpkEntry e;
                        const uint16_t pl = Get<uint16_t>(raw, pos + 4);
                        e.archive = Get<uint16_t>(raw, pos + 6);
                        e.offset = Get<uint32_t>(raw, pos + 8);
                        e.length = Get<uint32_t>(raw, pos + 12);
                        if (Get<uint16_t>(raw, pos + 16) != 0xFFFF) return false;
                        pos += 18;
                        if (pos + pl > raw.size()) return false;
                        e.preload.assign(raw.begin() + pos, raw.begin() + pos + pl);
                        pos += pl;
                        std::string full = dir == " " ? name : dir + "/" + name;
                        if (ext != " ") full += "." + ext;
                        entries[Lower(full)] = std::move(e);
                    }
                }
            }
        } catch (const Fail&) { return false; }
        return true;
    }
    bool Read(const std::string& name, std::vector<uint8_t>& out) const {
        auto it = entries.find(name);
        if (it == entries.end()) return false;
        const VpkEntry& e = it->second;
        out = e.preload;
        if (e.length == 0) return true;
        std::vector<uint8_t> rest;
        char ap[16];
        _snprintf_s(ap, sizeof(ap), _TRUNCATE, "_%03d.vpk", (int)e.archive);
        const bool ok = e.archive == 0x7FFF ? ReadPart(dirPath, dataBase + e.offset, e.length, rest)
                                            : ReadPart(prefix + ap, e.offset, e.length, rest);
        if (!ok) return false;
        out.insert(out.end(), rest.begin(), rest.end());
        return true;
    }
};

// the game's folders: a map is looked for in update, the DLCs and portal2 (each one's VPK, then loose files); other
// files (models' .phy) loose in the DLCs and portal2 first, then in their VPKs - as tools/brushfloors.py
struct GameFiles {
    std::string game;   // "...\Portal 2"
    std::map<std::string, std::unique_ptr<Vpk>> vpks;
    const Vpk* VpkOf(const char* root) {
        auto it = vpks.find(root);
        if (it != vpks.end()) return it->second.get();
        std::unique_ptr<Vpk> v(new Vpk());
        const std::string p = game + "\\" + root + "\\pak01_dir.vpk";
        if (!IsFile(p) || !v->Load(p)) v.reset();
        const Vpk* r = v.get();
        vpks[root] = std::move(v);
        return r;
    }
    bool ReadMap(const std::string& map, std::vector<uint8_t>& out) {
        std::string rel = "maps/" + map + ".bsp";
        for (char& c : rel) if (c == '\\') c = '/';
        for (const char* root : { "update", "portal2_dlc2", "portal2_dlc1", "portal2" }) {
            const Vpk* v = VpkOf(root);
            if (v && v->Read(Lower(rel), out)) return true;
            std::string loose = game + "\\" + root + "\\" + rel;
            for (char& c : loose) if (c == '/') c = '\\';
            if (IsFile(loose) && ReadWhole(loose, out)) return true;
        }
        return false;
    }
    bool ReadGameFile(std::string name, std::vector<uint8_t>& out) {
        name = Lower(name);
        for (char& c : name) if (c == '\\') c = '/';
        static const char* roots[] = { "portal2_dlc2", "portal2_dlc1", "portal2" };
        for (const char* root : roots) {
            std::string loose = game + "\\" + root + "\\" + name;
            for (char& c : loose) if (c == '/') c = '\\';
            if (IsFile(loose) && ReadWhole(loose, out)) return true;
        }
        for (const char* root : roots) {
            const Vpk* v = VpkOf(root);
            if (v && v->Read(name, out)) return true;
        }
        return false;
    }
};

// the map's own packed files (BSP lump 40, a zip: stored entries only) - custom models of a Workshop map
struct PakFile {
    std::map<std::string, std::pair<size_t, size_t>> files;   // lower-case name -> (offset in the lump, size)
    const std::vector<uint8_t>* data = nullptr;
    void Load(const std::vector<uint8_t>& lump) {
        data = &lump;
        try {
            if (lump.size() < 22) return;
            size_t eocd = std::string::npos;
            for (size_t i = lump.size() - 22 + 1; i-- > 0 && lump.size() - i <= 22 + 65535;)
                if (Get<uint32_t>(lump, i) == 0x06054B50) { eocd = i; break; }
            if (eocd == std::string::npos) return;
            const uint16_t n = Get<uint16_t>(lump, eocd + 10);
            size_t p = Get<uint32_t>(lump, eocd + 16);
            for (int k = 0; k < n; k++) {
                if (Get<uint32_t>(lump, p) != 0x02014B50) return;
                const uint16_t method = Get<uint16_t>(lump, p + 10);
                const uint32_t csize = Get<uint32_t>(lump, p + 20), usize = Get<uint32_t>(lump, p + 24);
                const uint16_t nl = Get<uint16_t>(lump, p + 28), xl = Get<uint16_t>(lump, p + 30), cl = Get<uint16_t>(lump, p + 32);
                const uint32_t local = Get<uint32_t>(lump, p + 42);
                if (p + 46 + nl > lump.size()) return;
                std::string name(reinterpret_cast<const char*>(lump.data() + p + 46), nl);
                p += 46 + nl + xl + cl;
                if (method != 0 || csize != usize) continue;
                if (Get<uint32_t>(lump, local) != 0x04034B50) continue;
                const size_t at = local + 30 + Get<uint16_t>(lump, local + 26) + Get<uint16_t>(lump, local + 28);
                if (at + usize > lump.size()) continue;
                std::string key = Lower(name);
                for (char& c : key) if (c == '\\') c = '/';
                files[key] = { at, usize };
            }
        } catch (const Fail&) {}
    }
    bool Read(std::string name, std::vector<uint8_t>& out) const {
        name = Lower(name);
        for (char& c : name) if (c == '\\') c = '/';
        auto it = files.find(name);
        if (it == files.end() || !data) return false;
        out.assign(data->begin() + it->second.first, data->begin() + it->second.first + it->second.second);
        return true;
    }
};

// ---------------------------------------------------------------- entities
struct Ent {
    std::vector<std::pair<std::string, std::string>> kv;
    std::map<std::string, std::string> low;   // first value of each key, key in lower case
    std::string classname;
    std::string Get(const char* k) const { auto it = low.find(Lower(k)); return it == low.end() ? std::string() : it->second; }
};
static std::vector<Ent> ParseEntities(const std::vector<uint8_t>& lump) {
    size_t end = lump.size();
    while (end > 0 && lump[end - 1] == 0) end--;
    std::vector<Ent> ents;
    bool in = false, haveKey = false;
    Ent cur; std::string key;
    for (size_t i = 0; i < end; i++) {
        const char c = (char)lump[i];
        if (c == '"') {
            size_t e = i + 1;
            while (e < end && lump[e] != '"') e++;
            if (e >= end) break;   // an unclosed quote matches nothing
            std::string s(reinterpret_cast<const char*>(lump.data() + i + 1), e - i - 1);
            i = e;
            if (!in) continue;
            if (!haveKey) { key = s; haveKey = true; }
            else { cur.kv.push_back({ key, s }); haveKey = false; }
        } else if (c == '{') {
            cur = Ent(); in = true; haveKey = false;
        } else if (c == '}') {
            if (in) {
                for (auto& p : cur.kv) { std::string k = Lower(p.first); if (!cur.low.count(k)) cur.low[k] = p.second; }
                cur.classname = Lower(cur.Get("classname"));
                ents.push_back(cur);
            }
            in = false; haveKey = false;
        }
    }
    return ents;
}
// (target, input) of every output, as chamber_scan.Ent.outputs
static void Outputs(const Ent& e, std::vector<std::pair<std::string, std::string>>& out) {
    for (auto& p : e.kv) {
        const std::string& v = p.second;
        const bool esc = v.find('\x1b') != std::string::npos;
        const char sep = esc ? '\x1b' : ',';
        std::vector<std::string> parts;
        size_t a = 0;
        for (;;) { size_t b = v.find(sep, a); parts.push_back(v.substr(a, b == std::string::npos ? std::string::npos : b - a)); if (b == std::string::npos) break; a = b + 1; }
        if (parts.size() >= 4 && (esc || Lower(p.first).compare(0, 2, "on") == 0)) out.push_back({ parts[0], parts[1] });
    }
}
static bool ModelIndex(const std::string& m, int& out) {   // "*12" -> 12 (Python int(model[1:]))
    if (m.size() < 2 || m[0] != '*') return false;
    char* e = nullptr;
    long v = strtol(m.c_str() + 1, &e, 10);
    if (!e || *e) return false;
    out = (int)v;
    return true;
}

// ---------------------------------------------------------------- geometry
typedef std::vector<std::array<double, 3>> Winding;
struct Plane { double n[3]; double d; };
static const double EPS = 0.01;

static Winding BaseWinding(const double n[3], double d) {
    int ax = 0;
    for (int i = 1; i < 3; i++) if (fabs(n[i]) > fabs(n[ax])) ax = i;
    double up[3] = { 0.0, 0.0, 1.0 };
    if (ax == 2) { up[0] = 1.0; up[2] = 0.0; }
    const double dot = up[0] * n[0] + up[1] * n[1] + up[2] * n[2];
    for (int i = 0; i < 3; i++) up[i] = up[i] - n[i] * dot;
    const double ln = sqrt(up[0] * up[0] + up[1] * up[1] + up[2] * up[2]);
    for (int i = 0; i < 3; i++) up[i] = up[i] / ln;
    const double right[3] = { up[1] * n[2] - up[2] * n[1], up[2] * n[0] - up[0] * n[2], up[0] * n[1] - up[1] * n[0] };
    double org[3];
    for (int i = 0; i < 3; i++) org[i] = n[i] * d;
    const double s = 65536.0;
    Winding w(4);
    for (int i = 0; i < 3; i++) {
        w[0][i] = org[i] - right[i] * s + up[i] * s;
        w[1][i] = org[i] + right[i] * s + up[i] * s;
        w[2][i] = org[i] + right[i] * s - up[i] * s;
        w[3][i] = org[i] - right[i] * s - up[i] * s;
    }
    return w;
}
static Winding Clip(const Winding& w, const double n[3], double d) {
    Winding out;
    const size_t m = w.size();
    for (size_t i = 0; i < m; i++) {
        const auto& p = w[i]; const auto& q = w[(i + 1) % m];
        const double dp = p[0] * n[0] + p[1] * n[1] + p[2] * n[2] - d;
        const double dq = q[0] * n[0] + q[1] * n[1] + q[2] * n[2] - d;
        if (dp <= EPS) out.push_back(p);
        if ((dp < -EPS && dq > EPS) || (dp > EPS && dq < -EPS)) {
            const double t = dp / (dp - dq);
            out.push_back({ p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t, p[2] + (q[2] - p[2]) * t });
        }
    }
    return out;
}
static double Area(const Winding& w) {
    double a[3] = { 0.0, 0.0, 0.0 };
    for (size_t i = 1; i + 1 < w.size(); i++) {
        double u[3], v[3];
        for (int k = 0; k < 3; k++) { u[k] = w[i][k] - w[0][k]; v[k] = w[i + 1][k] - w[0][k]; }
        a[0] += u[1] * v[2] - u[2] * v[1];
        a[1] += u[2] * v[0] - u[0] * v[2];
        a[2] += u[0] * v[1] - u[1] * v[0];
    }
    return 0.5 * sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2]);
}

// ---------------------------------------------------------------- the BSP
static const int LUMP_ENTITIES = 0, LUMP_PLANES = 1, LUMP_NODES = 5, LUMP_LEAFS = 10, LUMP_MODELS = 14,
    LUMP_LEAFBRUSHES = 17, LUMP_BRUSHES = 18, LUMP_BRUSHSIDES = 19, LUMP_GAME = 35, LUMP_PAKFILE = 40;
static const int CONTENTS_SOLID = 0x1, CONTENTS_WINDOW = 0x2, CONTENTS_GRATE = 0x8, CONTENTS_MOVEABLE = 0x4000,
    CONTENTS_PLAYERCLIP = 0x10000;
static const int PLAYER_SOLID = CONTENTS_SOLID | CONTENTS_WINDOW | CONTENTS_GRATE | CONTENTS_MOVEABLE | CONTENTS_PLAYERCLIP;
static const double MIN_UP = 0.7, WALL_CLIP_H = 40.0;
static const double STATIC_THIN = 12.0, STATIC_TALL = 24.0, STATIC_PAD = 5.0;

static bool Lump(const std::vector<uint8_t>& bsp, int idx, std::vector<uint8_t>& out) {
    const int32_t ofs = Get<int32_t>(bsp, 8 + idx * 16), len = Get<int32_t>(bsp, 8 + idx * 16 + 4);
    if (ofs < 0 || len < 0 || (size_t)ofs + (size_t)len > bsp.size()) throw Fail{ "lump out of the file" };
    out.assign(bsp.begin() + ofs, bsp.begin() + ofs + len);
    return !(len >= 4 && memcmp(out.data(), "LZMA", 4) == 0);
}

struct BrushModel { std::vector<std::pair<std::array<double, 3>, Winding>> floors; std::vector<std::vector<Plane>> solids; bool wall; double lo[3], hi[3]; };

struct Builder {
    GameFiles* files;
    PakFile pak;
    std::vector<uint8_t> pakLump;
    std::vector<Plane> planes;
    std::vector<std::array<int32_t, 3>> nodes;    // plane, child 0, child 1
    struct Leaf { int32_t contents; uint16_t first, num; };
    std::vector<Leaf> leafs;
    std::vector<uint16_t> leafbrushes;
    struct Brush { int32_t firstside, numsides, contents; };
    std::vector<Brush> brushes;
    struct Side { uint16_t plane; int8_t bevel; };
    std::vector<Side> sides;
    std::vector<int32_t> modelHead;
    std::vector<Ent> ents;
    std::string note;   // what was left out (logged)

    std::vector<int> ModelBrushes(int mi) {
        std::set<int> out;
        std::vector<int32_t> stack{ modelHead[mi] };
        while (!stack.empty()) {
            int32_t n = stack.back(); stack.pop_back();
            if (n < 0) {
                const size_t li = (size_t)(-1 - n);
                if (li >= leafs.size()) throw Fail{ "leaf index" };
                const Leaf& l = leafs[li];
                for (int k = 0; k < l.num; k++) {
                    if ((size_t)l.first + k >= leafbrushes.size()) break;   // (a Python slice stops at the end)
                    out.insert(leafbrushes[l.first + k]);
                }
            } else {
                if ((size_t)n >= nodes.size()) throw Fail{ "node index" };
                stack.push_back(nodes[n][1]); stack.push_back(nodes[n][2]);
            }
        }
        return std::vector<int>(out.begin(), out.end());
    }
    const Brush& BrushAt(int bi) { if ((size_t)bi >= brushes.size()) throw Fail{ "brush index" }; return brushes[bi]; }
    const Plane& SidePlane(int s) {
        if (s < 0 || (size_t)s >= sides.size() || sides[s].plane >= planes.size()) throw Fail{ "side index" };
        return planes[sides[s].plane];
    }
    std::vector<Plane> BrushPlanes(const Brush& b) {
        std::vector<Plane> out;
        for (int s = b.firstside; s < b.firstside + b.numsides; s++) out.push_back(SidePlane(s));
        return out;
    }

    bool WorldSolid(const double p[3]) {
        int32_t n = modelHead[0];
        int guard = 0;
        while (n >= 0) {
            if ((size_t)n >= nodes.size() || ++guard > 100000) throw Fail{ "node walk" };
            const Plane& pl = planes.at(nodes[n][0]);
            n = pl.n[0] * p[0] + pl.n[1] * p[1] + pl.n[2] * p[2] - pl.d >= 0 ? nodes[n][1] : nodes[n][2];
        }
        const Leaf& leaf = leafs.at((size_t)(-1 - n));
        if (leaf.contents & CONTENTS_SOLID) return true;
        for (int k = 0; k < leaf.num && (size_t)leaf.first + k < leafbrushes.size(); k++) {
            const Brush& b = BrushAt(leafbrushes[leaf.first + k]);
            if (!(b.contents & CONTENTS_SOLID)) continue;
            bool inside = true;
            for (int s = b.firstside; s < b.firstside + b.numsides && inside; s++) {
                const Plane& pl = SidePlane(s);
                if (!(pl.n[0] * p[0] + pl.n[1] * p[1] + pl.n[2] * p[2] <= pl.d)) inside = false;
            }
            if (inside) return true;
        }
        return false;
    }
    bool FlushWithFloor(const double lo[2], const double hi[2], double top) {
        const double pts[4][2] = { { (lo[0] + hi[0]) * 0.5, lo[1] - 4 }, { (lo[0] + hi[0]) * 0.5, hi[1] + 4 },
                                   { lo[0] - 4, (lo[1] + hi[1]) * 0.5 }, { hi[0] + 4, (lo[1] + hi[1]) * 0.5 } };
        for (auto& xy : pts) {
            const double below[3] = { xy[0], xy[1], top - 2 }, above[3] = { xy[0], xy[1], top + 2 };
            if (WorldSolid(below) && !WorldSolid(above)) return true;
        }
        return false;
    }

    // ---- static props
    std::vector<std::pair<std::array<double, 3>, std::array<double, 3>>> PhyPieces(const std::string& model,
            std::map<std::string, std::vector<std::pair<std::array<double, 3>, std::array<double, 3>>>>& cache) {
        auto it = cache.find(model);
        if (it != cache.end()) return it->second;
        std::vector<std::pair<std::array<double, 3>, std::array<double, 3>>> out;
        std::vector<uint8_t> d;
        const std::string lm = Lower(model);
        bool have = false;
        if (lm.size() >= 4 && lm.compare(lm.size() - 4, 4, ".mdl") == 0) {
            const std::string phy = model.substr(0, model.size() - 4) + ".phy";
            have = files->ReadGameFile(phy, d) || pak.Read(phy, d);
        }
        try {
            if (have) {
                const int32_t hsize = Get<int32_t>(d, 0), nsolid = Get<int32_t>(d, 8);
                int64_t p = hsize;
                for (int s = 0; s < nsolid; s++) {
                    const int32_t ssize = Get<int32_t>(d, (size_t)p);
                    const int64_t base = p + 4;
                    p = base + ssize;
                    if (base < 0 || (size_t)base + 4 > d.size() || memcmp(d.data() + base, "VPHY", 4) != 0) { out.clear(); break; }
                    const int64_t surf = base + 28;
                    const int32_t root = Get<int32_t>(d, (size_t)(surf + 32));
                    std::vector<int64_t> stack{ surf + root }, ledges;
                    int guard = 0;
                    while (!stack.empty()) {
                        if (++guard > 1000000) throw Fail{ "ledge tree" };
                        const int64_t nd = stack.back(); stack.pop_back();
                        if (nd < 0) throw Fail{ "ledge node" };
                        const int32_t right = Get<int32_t>(d, (size_t)nd), lofs = Get<int32_t>(d, (size_t)nd + 4);
                        if (right == 0) ledges.push_back(nd + lofs);
                        else { stack.push_back(nd + 28); stack.push_back(nd + right); }
                    }
                    for (int64_t q : ledges) {
                        if (q < 0) throw Fail{ "ledge" };
                        const int32_t pofs = Get<int32_t>(d, (size_t)q);
                        const int16_t ntri = Get<int16_t>(d, (size_t)q + 12);
                        std::set<uint32_t> idx;
                        for (int t = 0; t < ntri; t++)
                            for (int k = 0; k < 3; k++) idx.insert(Get<uint32_t>(d, (size_t)(q + 16 + t * 16 + 4 + k * 4)) & 0xFFFF);
                        if (idx.empty()) continue;
                        std::array<double, 3> lo = { 1e300, 1e300, 1e300 }, hi = { -1e300, -1e300, -1e300 };
                        for (uint32_t i : idx) {
                            const size_t at = (size_t)(q + pofs + (int64_t)i * 16);
                            const double x = Get<float>(d, at), y = Get<float>(d, at + 4), z = Get<float>(d, at + 8);
                            const double c[3] = { x / 0.0254, z / 0.0254, -y / 0.0254 };
                            for (int k = 0; k < 3; k++) { lo[k] = (std::min)(lo[k], c[k]); hi[k] = (std::max)(hi[k], c[k]); }
                        }
                        out.push_back({ lo, hi });
                    }
                }
            }
        } catch (const Fail&) { out.clear(); }
        cache[model] = out;
        return out;
    }
    static void AngleAxes(const double a[3], double f[3], double l[3], double u[3]) {
        const double rad = 3.141592653589793 / 180.0;   // (math.radians: x * (pi / 180))
        const double sp = sin(a[0] * rad), cp = cos(a[0] * rad);
        const double sy = sin(a[1] * rad), cy = cos(a[1] * rad);
        const double sr = sin(a[2] * rad), cr = cos(a[2] * rad);
        f[0] = cp * cy; f[1] = cp * sy; f[2] = -sp;
        const double right[3] = { -sr * sp * cy + cr * sy, -sr * sp * sy - cr * cy, -sr * cp };
        u[0] = cr * sp * cy + sr * sy; u[1] = cr * sp * sy - sr * cy; u[2] = cr * cp;
        for (int i = 0; i < 3; i++) l[i] = -right[i];
    }
    std::vector<std::vector<Plane>> StaticWalls(const std::vector<uint8_t>& bsp) {
        std::vector<std::vector<Plane>> out;
        std::vector<uint8_t> gl;
        if (!Lump(bsp, LUMP_GAME, gl)) { note += " static props: game lump compressed;"; return out; }
        const int32_t n = Get<int32_t>(gl, 0);
        for (int i = 0; i < n; i++) {
            const size_t e = 4 + (size_t)i * 16;
            if (e + 16 > gl.size()) throw Fail{ "game lump directory" };
            if (memcmp(gl.data() + e, "prps", 4) != 0) continue;
            const int32_t gofs = Get<int32_t>(gl, e + 8), glen = Get<int32_t>(gl, e + 12);
            if (gofs < 0 || glen < 0 || (size_t)gofs + (size_t)glen > bsp.size()) throw Fail{ "static prop lump" };
            std::vector<uint8_t> d(bsp.begin() + gofs, bsp.begin() + gofs + glen);
            if (d.size() >= 4 && memcmp(d.data(), "LZMA", 4) == 0) { note += " static props: compressed;"; return out; }
            size_t p = 0;
            const int32_t nd = Get<int32_t>(d, p); p += 4;
            std::vector<std::string> names;
            for (int k = 0; k < nd; k++) {
                if (p + (size_t)(k + 1) * 128 > d.size()) throw Fail{ "prop names" };
                const char* s = reinterpret_cast<const char*>(d.data() + p + (size_t)k * 128);
                names.push_back(std::string(s, strnlen(s, 128)));
            }
            p += 128 * (size_t)nd;
            const int32_t nl = Get<int32_t>(d, p); p += 4 + 2 * (size_t)nl;
            const int32_t npr = Get<int32_t>(d, p); p += 4;
            if (npr <= 0) return out;
            const size_t size = (d.size() - p) / (size_t)npr;
            std::map<std::string, std::vector<std::pair<std::array<double, 3>, std::array<double, 3>>>> cache;
            for (int k = 0; k < npr; k++) {
                const size_t q = p + (size_t)k * size;
                const double o[3] = { Get<float>(d, q), Get<float>(d, q + 4), Get<float>(d, q + 8) };
                const double a[3] = { Get<float>(d, q + 12), Get<float>(d, q + 16), Get<float>(d, q + 20) };
                const uint16_t mi = Get<uint16_t>(d, q + 24);
                const uint8_t solid = Get<uint8_t>(d, q + 30);
                if (mi >= names.size()) throw Fail{ "prop model index" };
                if (solid != 6) continue;
                double f[3], l[3], u[3];
                AngleAxes(a, f, l, u);
                if (u[2] < 0.95) continue;
                for (auto& piece : PhyPieces(names[mi], cache)) {
                    std::array<double, 3> lo = piece.first, hi = piece.second;
                    const double ex[3] = { hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2] };
                    if ((std::min)(ex[0], ex[1]) > STATIC_THIN || ex[2] < STATIC_TALL) continue;
                    lo = { lo[0] - STATIC_PAD, lo[1] - STATIC_PAD, lo[2] };
                    hi = { hi[0] + STATIC_PAD, hi[1] + STATIC_PAD, hi[2] };
                    auto dot = [](const double* nn, const double* c) { return nn[0] * c[0] + nn[1] * c[1] + nn[2] * c[2]; };
                    std::vector<Plane> pl;
                    const double* axes[3] = { f, l, u };
                    for (int k = 0; k < 3; k++) {
                        const double* ax = axes[k];
                        pl.push_back({ { ax[0], ax[1], ax[2] }, dot(ax, o) + hi[k] });
                        pl.push_back({ { -ax[0], -ax[1], -ax[2] }, -(dot(ax, o) + lo[k]) });
                    }
                    std::vector<std::array<double, 3>> corners;
                    for (double x : { lo[0], hi[0] }) for (double y : { lo[1], hi[1] }) for (double z : { lo[2], hi[2] })
                        corners.push_back({ o[0] + f[0] * x + l[0] * y + u[0] * z, o[1] + f[1] * x + l[1] * y + u[1] * z,
                                            o[2] + f[2] * x + l[2] * y + u[2] * z });
                    for (int ii = 0; ii < 3; ii++) {
                        double mx = -1e300, mn = 1e300;
                        for (auto& c : corners) { mx = (std::max)(mx, c[ii]); mn = (std::min)(mn, c[ii]); }
                        bool has = false;
                        for (auto& q2 : pl) if (fabs(q2.n[ii] - 1.0) < 1e-4) has = true;
                        if (!has) { Plane np = { { 0.0, 0.0, 0.0 }, mx }; np.n[ii] = 1.0; pl.push_back(np); }
                        has = false;
                        for (auto& q2 : pl) if (fabs(q2.n[ii] + 1.0) < 1e-4) has = true;
                        if (!has) { Plane np = { { 0.0, 0.0, 0.0 }, -mn }; np.n[ii] = -1.0; pl.push_back(np); }
                    }
                    for (auto& q2 : pl) for (int c = 0; c < 3; c++) {
                        double v = q2.n[c];
                        if (fabs(v) < 1e-5) v = 0.0;
                        else if (fabs(fabs(v) - 1.0) < 1e-5) v = v > 0 ? 1.0 : -1.0;
                        q2.n[c] = v;
                    }
                    out.push_back(pl);
                }
            }
            // (brushfloors.py reads the first static prop lump only)
            return out;
        }
        return out;
    }

    // ---- everything: the script file's text, or false (note says why)
    bool Build(const std::vector<uint8_t>& bsp, std::string& text) {
        if (bsp.size() < 8 + 64 * 16 || memcmp(bsp.data(), "VBSP", 4) != 0) { note = "not a VBSP file"; return false; }
        std::vector<uint8_t> L;
        if (!Lump(bsp, LUMP_PLANES, L)) { note = "compressed lumps"; return false; }
        for (size_t i = 0; i + 20 <= L.size(); i += 20)
            planes.push_back({ { Get<float>(L, i), Get<float>(L, i + 4), Get<float>(L, i + 8) }, Get<float>(L, i + 12) });
        if (!Lump(bsp, LUMP_NODES, L)) { note = "compressed lumps"; return false; }
        for (size_t i = 0; i + 32 <= L.size(); i += 32) nodes.push_back({ Get<int32_t>(L, i), Get<int32_t>(L, i + 4), Get<int32_t>(L, i + 8) });
        if (!Lump(bsp, LUMP_LEAFS, L)) { note = "compressed lumps"; return false; }
        for (size_t i = 0; i + 32 <= L.size(); i += 32) leafs.push_back({ Get<int32_t>(L, i), Get<uint16_t>(L, i + 24), Get<uint16_t>(L, i + 26) });
        if (!Lump(bsp, LUMP_LEAFBRUSHES, L)) { note = "compressed lumps"; return false; }
        for (size_t i = 0; i + 2 <= L.size(); i += 2) leafbrushes.push_back(Get<uint16_t>(L, i));
        if (!Lump(bsp, LUMP_BRUSHES, L)) { note = "compressed lumps"; return false; }
        for (size_t i = 0; i + 12 <= L.size(); i += 12) brushes.push_back({ Get<int32_t>(L, i), Get<int32_t>(L, i + 4), Get<int32_t>(L, i + 8) });
        if (!Lump(bsp, LUMP_BRUSHSIDES, L)) { note = "compressed lumps"; return false; }
        for (size_t i = 0; i + 8 <= L.size(); i += 8) sides.push_back({ Get<uint16_t>(L, i), Get<int8_t>(L, i + 6) });
        if (!Lump(bsp, LUMP_MODELS, L)) { note = "compressed lumps"; return false; }
        for (size_t i = 0; i + 48 <= L.size(); i += 48) modelHead.push_back(Get<int32_t>(L, i + 36));
        if (modelHead.empty()) { note = "no models"; return false; }
        if (!Lump(bsp, LUMP_ENTITIES, L)) { note = "compressed lumps"; return false; }
        ents = ParseEntities(L);
        if (Lump(bsp, LUMP_PAKFILE, pakLump)) pak.Load(pakLump);

        static const std::set<std::string> CLASSES = { "func_brush", "func_door", "func_door_rotating", "func_movelinear",
            "func_tracktrain", "func_rotating", "func_platrot", "func_physbox", "func_wall", "func_wall_toggle",
            "func_breakable", "func_button", "func_rot_button", "func_train", "func_water_analog" };
        static const std::set<std::string> ROTATING = { "func_door_rotating", "func_rotating", "func_platrot", "func_rot_button" };
        static const std::set<std::string> SWITCH = { "enable", "disable", "toggle", "enablecollision", "disablecollision", "turnon", "turnoff" };

        std::set<std::string> toggled;
        for (auto& e : ents) {
            std::vector<std::pair<std::string, std::string>> outs;
            Outputs(e, outs);
            for (auto& o : outs) if (SWITCH.count(Lower(o.second))) toggled.insert(Lower(o.first));
        }

        std::map<int, BrushModel> result;   // by model number
        for (auto& e : ents) {
            if (!CLASSES.count(e.classname)) continue;
            const std::string model = e.Get("model");
            int mi;
            if (model.empty() || model[0] != '*' || !ModelIndex(model, mi) || result.count(mi)) continue;
            if (e.classname == "func_brush" && e.Get("Solidity") == "1") continue;
            if (mi <= 0 || (size_t)mi >= modelHead.size()) continue;
            BrushModel bm;
            bm.wall = e.Get("StartDisabled") != "1" && !toggled.count(Lower(e.Get("targetname")));
            for (int k = 0; k < 3; k++) { bm.lo[k] = 1e9; bm.hi[k] = -1e9; }
            for (int bi : ModelBrushes(mi)) {
                const Brush& b = BrushAt(bi);
                if (!(b.contents & PLAYER_SOLID)) continue;
                std::vector<Plane> bplanes = BrushPlanes(b);
                bm.solids.push_back(bplanes);
                for (int s = b.firstside; s < b.firstside + b.numsides; s++) {
                    if (sides[s].bevel) continue;
                    const Plane& pl = SidePlane(s);
                    Winding w = BaseWinding(pl.n, pl.d);
                    for (auto& o : bplanes) {
                        if (o.n[0] * pl.n[0] + o.n[1] * pl.n[1] + o.n[2] * pl.n[2] > 0.9999 && fabs(o.d - pl.d) < 0.1) continue;
                        w = Clip(w, o.n, o.d);
                        if (w.size() < 3) break;
                    }
                    if (w.size() < 3) continue;
                    for (auto& p : w) for (int k = 0; k < 3; k++) { bm.lo[k] = (std::min)(bm.lo[k], p[k]); bm.hi[k] = (std::max)(bm.hi[k], p[k]); }
                    if (Area(w) < 64.0 || (pl.n[2] < MIN_UP && !ROTATING.count(e.classname))) continue;
                    bm.floors.push_back({ { pl.n[0], pl.n[1], pl.n[2] }, w });
                }
            }
            if (!bm.solids.empty()) result[mi] = bm;
        }

        std::set<int> cleansers, cleansersOff;
        std::map<int, std::pair<std::string, bool>> cats;
        for (auto& e : ents) {
            int mi;
            const std::string model = e.Get("model");
            if (e.classname == "trigger_portal_cleanser" && !model.empty() && model[0] == '*' && ModelIndex(model, mi)) {
                if (e.Get("StartDisabled") != "1" && !toggled.count(Lower(e.Get("targetname")))) cleansers.insert(mi);
                if (e.Get("StartDisabled") == "1") cleansersOff.insert(mi);
            }
            if (e.classname == "trigger_catapult" && !model.empty() && model[0] == '*' && !e.Get("launchTarget").empty() && ModelIndex(model, mi)) {
                const bool on = e.Get("StartDisabled") != "1" && !toggled.count(Lower(e.Get("targetname")));
                cats[mi] = { e.Get("launchTarget"), on };   // (the last one of a model wins, as a Python dict)
            }
        }

        struct ClipCand { std::vector<Plane> planes; double top, bot, lo[2], hi[2]; bool boxed, floor; };
        std::vector<ClipCand> cands;
        for (int bi : ModelBrushes(0)) {
            const Brush& b = BrushAt(bi);
            if (!(b.contents & CONTENTS_PLAYERCLIP) || (b.contents & (CONTENTS_SOLID | CONTENTS_WINDOW | CONTENTS_GRATE))) continue;
            std::vector<Plane> bplanes = BrushPlanes(b);
            bool haveTop = false, haveBot = false, sloped = false;
            double top = 0, bot = 0;
            double lo[2] = { 0, 0 }, hi[2] = { 0, 0 };
            bool haveLo[2] = { false, false }, haveHi[2] = { false, false };
            for (auto& pl : bplanes) {
                const double nz = pl.n[2], d = pl.d;
                if (nz > 0.999) { top = haveTop ? (std::min)(top, d) : d; haveTop = true; }
                else if (nz < -0.999) { bot = haveBot ? (std::max)(bot, -d) : -d; haveBot = true; }
                else if (nz > 0.05) sloped = true;
                for (int k = 0; k < 2; k++) {
                    const double c = pl.n[k];
                    if (c > 0.999) { hi[k] = d; haveHi[k] = true; }
                    else if (c < -0.999) { lo[k] = -d; haveLo[k] = true; }
                }
            }
            if (!haveTop || !haveBot || sloped) continue;
            ClipCand c;
            c.planes = bplanes; c.top = top; c.bot = bot;
            c.lo[0] = lo[0]; c.lo[1] = lo[1]; c.hi[0] = hi[0]; c.hi[1] = hi[1];
            c.boxed = haveLo[0] && haveLo[1] && haveHi[0] && haveHi[1];
            c.floor = c.boxed && FlushWithFloor(lo, hi, top);
            cands.push_back(c);
        }
        // (a thin one too: a Puzzle Maker grating or glass laid over goo is a 4u clip slab flush with the floor around
        // it, under a picture with no collision of its own - report 65). A grating of several tiles is several slabs,
        // and only those at its rim are flush with the floor: a thin slab level with a clip floor it shares a side with
        // is one too (report 67: a ping aimed down the middle of the grating went through it into the goo).
        for (bool grown = true; grown;) {
            grown = false;
            for (auto& c : cands) {
                if (c.floor || !c.boxed || c.top - c.bot >= WALL_CLIP_H) continue;
                for (auto& o : cands) {
                    if (!o.floor || fabs(o.top - c.top) >= 0.5) continue;
                    const double ox = (std::min)(o.hi[0], c.hi[0]) - (std::max)(o.lo[0], c.lo[0]);
                    const double oy = (std::min)(o.hi[1], c.hi[1]) - (std::max)(o.lo[1], c.lo[1]);
                    if (ox >= -0.5 && oy >= -0.5 && (ox > 1.0 || oy > 1.0)) { c.floor = true; grown = true; break; }
                }
            }
        }
        std::vector<std::vector<Plane>> clips;
        std::vector<Winding> clipFloors;
        for (auto& c : cands) {
            const std::vector<Plane>& bplanes = c.planes;
            const double top = c.top, bot = c.bot;
            if (c.floor) {
                const double up[3] = { 0.0, 0.0, 1.0 };
                Winding w = BaseWinding(up, top);
                for (auto& o : bplanes) {
                    if (o.n[2] > 0.999) continue;
                    w = Clip(w, o.n, o.d);
                    if (w.size() < 3) break;
                }
                if (w.size() >= 3 && Area(w) >= 64.0) clipFloors.push_back(w);
                continue;
            }
            if (top - bot < WALL_CLIP_H) continue;
            clips.push_back(bplanes);
        }
        std::vector<std::vector<Plane>> statics;
        try { statics = StaticWalls(bsp); } catch (const Fail& f) { note += std::string(" static props: ") + f.what + ";"; statics.clear(); }

        // ---- the text, as brushfloors.py write_nut
        std::string t;
        char buf[512];
        auto add = [&](const char* fmt, ...) {
            va_list ap; va_start(ap, fmt);
            _vsnprintf_s(buf, sizeof(buf), _TRUNCATE, fmt, ap);
            va_end(ap);
            t += buf;
        };
        auto planesText = [&](const std::vector<Plane>& bp) {
            t += "[";
            for (size_t i = 0; i < bp.size(); i++) add("%s%.4f, %.4f, %.4f, %.2f", i ? ", " : "", bp[i].n[0], bp[i].n[1], bp[i].n[2], bp[i].d);
            t += "]";
        };
        auto pointsText = [&](const Winding& w) {
            for (size_t i = 0; i < w.size(); i++) add("%s%.1f, %.1f, %.1f", i ? ", " : "", w[i][0], w[i][1], w[i][2]);
        };
        t += "// Generated by tools/brushfloors.py - collision of brush entities (model space). Do not edit.\n";
        t += "// floors: [nx, ny, nz, [polygon xyz...]]   solids: convex brushes [nx, ny, nz, d, ...] (inside: n.p <= d)\n";
        t += "// wall: false when the map switches the brush on/off (state unknown) -> floor only\n";
        t += "::SoloBrushFloorData <- {\n";
        for (auto& kv : result) {
            const BrushModel& d = kv.second;
            add("\t[\"*%d\"] = { wall = %s, lo = Vector(%.1f, %.1f, %.1f), hi = Vector(%.1f, %.1f, %.1f), floors = [", kv.first,
                d.wall ? "true" : "false", d.lo[0], d.lo[1], d.lo[2], d.hi[0], d.hi[1], d.hi[2]);
            for (size_t i = 0; i < d.floors.size(); i++) {
                add("%s[%.4f, %.4f, %.4f, [", i ? ", " : "", d.floors[i].first[0], d.floors[i].first[1], d.floors[i].first[2]);
                pointsText(d.floors[i].second);
                t += "]]";
            }
            t += "], solids = [";
            for (size_t i = 0; i < d.solids.size(); i++) { if (i) t += ", "; planesText(d.solids[i]); }
            t += "] },\n";
        }
        t += "}\n";
        t += "// always-on fizzlers (trigger_portal_cleanser models)\n::SoloStaticCleansers <- [";
        { bool first = true; for (int m : cleansers) { add("%s\"*%d\"", first ? "" : ", ", m); first = false; } }
        t += "]\n// fizzlers that start switched off (trigger_portal_cleanser models)\n::SoloStartOffCleansers <- [";
        { bool first = true; for (int m : cleansersOff) { add("%s\"*%d\"", first ? "" : ", ", m); first = false; } }
        t += "]\n// world player-clip walls (convex brushes, world space): TraceLine does not see them\n::SoloWorldClips <- [";
        for (size_t i = 0; i < clips.size(); i++) { if (i) t += ", "; planesText(clips[i]); }
        t += "]\n// world player clips that fill a hole in a floor (top flush with the floor beside): their top faces, world space\n::SoloWorldClipFloors <- [";
        for (size_t i = 0; i < clipFloors.size(); i++) { if (i) t += ", "; t += "["; pointsText(clipFloors[i]); t += "]"; }
        t += "]\n// thin upright pieces of solid static props (railings), grown sideways (convex brushes, world space)\n::SoloStaticSolids <- [";
        for (size_t i = 0; i < statics.size(); i++) { if (i) t += ", "; planesText(statics[i]); }
        t += "]\n// catapult triggers with a launch target (trigger_catapult models): target name, on = always on\n::SoloCatapultData <- {";
        { bool first = true; for (auto& c : cats) {
            std::string target;
            for (char ch : c.second.first) if (ch != '"') target += ch;
            if (!first) t += ", ";
            first = false;
            add("[\"*%d\"] = { target = \"", c.first); t += target; t += "\", on = "; t += c.second.second ? "true" : "false"; t += " }";
        } }
        t += "}\n";
        text.swap(t);
        return true;
    }
};

// The floor data script of map (its name as the game has it: "mp_coop_doors", "workshop\123\456") from the game in
// gameDir ("...\Portal 2"). False when the map or its format could not be read; why is in log.
static bool BuildMapNut(const std::string& gameDir, const std::string& map, std::string& text, std::string& log) {
    GameFiles files;
    files.game = gameDir;
    std::vector<uint8_t> bsp;
    if (!files.ReadMap(map, bsp)) { log = "map file not found"; return false; }
    Builder b;
    b.files = &files;
    bool ok = false;
    try { ok = b.Build(bsp, text); } catch (const Fail& f) { b.note = std::string("bad map data: ") + f.what; ok = false; }
    catch (const std::exception& e) { b.note = std::string("bad map data: ") + e.what(); ok = false; }
    log = b.note;
    return ok;
}

}   // namespace solo_floors
