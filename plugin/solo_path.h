// Native C++ pathfinder for Portal 2 Alone (included by plugin/solo_radial.cpp).
// Runs grid A* + centering + reverse smoothing + portal lanes directly against IEngineTrace (MASK_PLAYERSOLID),
// with cell floor/wall caching, integer keys, weighted heuristic, and GameFrame time slicing (<= 6ms/tick).

#pragma once

#include <unordered_map>
#include <algorithm>
#include <cstdint>

namespace solo_path {

static constexpr float CELL = 24.0f;
static constexpr float STEP_UP = 18.0f;
static constexpr float JUMP_UP = 44.0f;
static constexpr float MAX_DROP = 1200.0f;
static constexpr float KNEE = 20.0f;
static constexpr float HEAD = 60.0f;
static constexpr float BODY_H = 72.0f;   // the standing player box's height
static constexpr float HALF = 13.0f;
static constexpr float SMOOTH_HALF = 26.0f;
static constexpr float WALL_CLEAR = 32.0f;
// a drop near a cell costs like a wall does (WallCost): no floor 24u out in a direction, or 48u out along an axis
static constexpr float LEDGE_NEAR = 24.0f;
static constexpr float LEDGE_FAR = 48.0f;
static constexpr float LEDGE_NEAR_COST = 10.0f;
static constexpr float LEDGE_FAR_COST = 4.0f;
// a smoothing shortcut keeps floor this far out to each side of the centre line
static constexpr float SMOOTH_FLOOR_SIDE = 12.0f;
static constexpr float CENTER_PROBE = 96.0f;
static constexpr float PORTAL_COST = 64.0f;
static constexpr float PORTAL_HALF_H = 54.0f;
static constexpr float PORTAL_LANE_MAX = 14.0f;
static constexpr float WALK_SPEED = 175.0f;
static constexpr float GRAVITY = 600.0f;
static constexpr float FUNNEL_R = 55.0f;
static constexpr float FUNNEL_JUMP = 36.0f + 44.0f + 55.0f - 16.0f;
// from repulsion gel: a jump on it bounces the body up at bounce_paint_min_speed, 500 (funnel.nut SOLO_FUNNEL_GEL_JUMP)
static constexpr float FUNNEL_GEL_JUMP = 36.0f + 500.0f * 500.0f / (2.0f * 600.0f) + 55.0f - 8.0f;
// how far below the body's centre a beam can be dropped into off a ledge (funnel.nut SOLO_FUNNEL_DROP)
static constexpr float FUNNEL_DROP = 600.0f;
static constexpr float GEL_SPEED = 485.0f;
// propulsion paint (propulsion.nut SOLO_PROPULSION_*)
static constexpr float PROP_MAX = 800.0f;
static constexpr float PROP_ACCEL = 500.0f;
static constexpr float PROP_RAMP_ACCEL = 1000.0f;
static constexpr int PROP_SAMPLES = 12;
// long jump: a propulsion strip straight into bounce paint (longjump.nut SOLO_LONGJUMP_*)
static constexpr float LONGJUMP_VZ = 490.0f;
static constexpr float LONGJUMP_MIN_ORANGE = 72.0f;
static constexpr float LONGJUMP_TRIM_LO = 0.80f;
static constexpr float LONGJUMP_TRIM_HI = 1.12f;
static constexpr int LONGJUMP_CELLS = 40;
// speed paint preference (official gel maps, solo_path_begin flag 8): a walking step off a speed painted cell costs this
// much of its length (a run from walking speed at PROP_ACCEL averages ~0.6 of the time over 150u, ~0.45 over 300u)
static constexpr float SPEED_WALK_COST = 0.5f;
// speed paint patches the heuristic heads for: a floor survey around start and goal at search start
static constexpr float SPEED_SCAN_STEP = 48.0f;
static constexpr float SPEED_SCAN_MARGIN = 480.0f;
static constexpr int SPEED_SCAN_MAX = 3600;
static constexpr int SPEED_BLOB_MIN = 3;
static constexpr int SPEED_BLOB_HINTS = 64;
static constexpr int SPEED_HINTS_MAX = 256;
static constexpr float HEURISTIC_W = 1.2f;
static constexpr double SLICE_MS = 6.0;

// CONTENTS_SOLID | CONTENTS_WINDOW | CONTENTS_GRATE | CONTENTS_MOVEABLE | CONTENTS_PLAYERCLIP
static constexpr unsigned int MASK_PATH = 0x1u | 0x2u | 0x8u | 0x4000u | 0x10000u;

enum WpType : int {
    WP_WALK = 0,
    WP_JUMP = 1,
    WP_DROP = 2,
    WP_LEAP = 3,
    WP_LEAPJUMP = 4,
    WP_PORTAL = 5,
    WP_PORTAL_FLIGHT = 6,
    WP_FUNNEL = 7,
    WP_GEL = 8,
    WP_WALLJUMP = 9,
    WP_PROPULSION = 10,
    WP_LONGJUMP = 11
};

struct Vec {
    float x = 0, y = 0, z = 0;
    constexpr Vec() = default;
    constexpr Vec(float a, float b, float c) : x(a), y(b), z(c) {}
    Vec operator+(const Vec& o) const { return { x + o.x, y + o.y, z + o.z }; }
    Vec operator-(const Vec& o) const { return { x - o.x, y - o.y, z - o.z }; }
    Vec operator*(float s) const { return { x * s, y * s, z * s }; }
};

static inline float Dot(const Vec& a, const Vec& b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static inline float LenSq(const Vec& v) { return v.x * v.x + v.y * v.y + v.z * v.z; }
static inline float Len(const Vec& v) { return sqrtf(LenSq(v)); }
static inline float FlatLenSq(const Vec& v) { return v.x * v.x + v.y * v.y; }
static inline float FlatLen(const Vec& v) { return sqrtf(FlatLenSq(v)); }
static inline Vec Flat(const Vec& v) { return { v.x, v.y, 0.0f }; }
static inline Vec Norm(const Vec& v) { float l = Len(v); return l > 0.0001f ? v * (1.0f / l) : Vec{}; }
static inline Vec FlatNorm(const Vec& v) { float l = FlatLen(v); return l > 0.0001f ? Vec{ v.x / l, v.y / l, 0.0f } : Vec{}; }

static constexpr Vec DIRS[8] = {
    { 1.0f, 0.0f, 0.0f }, { -1.0f, 0.0f, 0.0f }, { 0.0f, 1.0f, 0.0f }, { 0.0f, -1.0f, 0.0f },
    { 0.70710678f, 0.70710678f, 0.0f }, { 0.70710678f, -0.70710678f, 0.0f },
    { -0.70710678f, 0.70710678f, 0.0f }, { -0.70710678f, -0.70710678f, 0.0f }
};

static inline int64_t CellKey(const Vec& p) {
    int64_t ix = (int64_t)floorf(p.x / CELL + 0.5f) + 32768;
    int64_t iy = (int64_t)floorf(p.y / CELL + 0.5f) + 32768;
    int64_t iz = (int64_t)floorf((p.z + 20.0f) / 40.0f) + 32768;
    return (ix & 0xFFFFLL) | ((iy & 0xFFFFLL) << 16) | ((iz & 0xFFFFLL) << 32);
}

static inline uint64_t FloorCacheKey(float x, float y) {
    int64_t qx = (int64_t)floorf(x * 0.5f + 0.5f) + 1048576;
    int64_t qy = (int64_t)floorf(y * 0.5f + 0.5f) + 1048576;
    return ((uint64_t)(qx & 0xFFFFFFFFULL) << 32) | (uint64_t)(qy & 0xFFFFFFFFULL);
}

static inline float FallTime(float vz, float h) {
    float disc = vz * vz + 2.0f * GRAVITY * h;
    if (disc < 0.0f) return -1.0f;
    return (vz + sqrtf(disc)) / GRAVITY;
}

// ---- Engine trace filter & SEH-safe POD wrapper ----

class PathSkipFilter {
public:
    virtual bool ShouldHitEntity(void* ent, int) {
        for (int i = 0; i < skipCount; ++i) {
            if (ent == skipPtrs[i]) return false;
        }
        return true;
    }
    virtual int GetTraceType() { return 0; }

    void* const* skipPtrs = nullptr;
    int skipCount = 0;
};

struct TraceRes {
    float frac = 1.0f;
    Vec endpos;
    Vec normal;
    bool hit = false;
    bool startsolid = false;
    bool onBridge = false;
};

static bool RawTraceRay(const Vec& a, const Vec& b, unsigned int mask, PathSkipFilter* filter, TraceRes* out) {
    if (!g_enginetrace) return false;
    SoloRay ray = {};
    ray.start[0] = a.x; ray.start[1] = a.y; ray.start[2] = a.z;
    ray.delta[0] = b.x - a.x; ray.delta[1] = b.y - a.y; ray.delta[2] = b.z - a.z;
    ray.isRay = true;
    ray.isSwept = (ray.delta[0] != 0.0f || ray.delta[1] != 0.0f || ray.delta[2] != 0.0f);
    alignas(16) char tr[256] = {};
    __try {
        typedef void(__thiscall* TraceRayFn)(void*, const SoloRay&, unsigned int, void*, void*);
        auto traceRay = reinterpret_cast<TraceRayFn>((*reinterpret_cast<void***>(g_enginetrace))[5]);
        traceRay(g_enginetrace, ray, mask, filter, tr);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
    const float* endp = reinterpret_cast<const float*>(tr + 12);
    const float* norm = reinterpret_cast<const float*>(tr + 24);
    out->frac = *reinterpret_cast<const float*>(tr + 44);
    out->startsolid = (tr[55] != 0);
    out->hit = (out->frac < 1.0f) || out->startsolid;
    out->endpos = { endp[0], endp[1], endp[2] };
    out->normal = { norm[0], norm[1], norm[2] };
    out->onBridge = false;
    if (out->hit) {
        __try {
            const char* surf = *reinterpret_cast<const char* const*>(tr + 60);
            if (surf && strcmp(surf, "hard_light_bridge") == 0) out->onBridge = true;
        } __except (EXCEPTION_EXECUTE_HANDLER) {}
    }
    return true;
}

static bool RawTraceHull(const Vec& a, const Vec& b, const Vec& mins, const Vec& maxs, unsigned int mask, PathSkipFilter* filter, TraceRes* out) {
    if (!g_enginetrace) return false;
    SoloRay ray = {};
    ray.delta[0] = b.x - a.x; ray.delta[1] = b.y - a.y; ray.delta[2] = b.z - a.z;
    ray.extents[0] = (maxs.x - mins.x) * 0.5f;
    ray.extents[1] = (maxs.y - mins.y) * 0.5f;
    ray.extents[2] = (maxs.z - mins.z) * 0.5f;
    float offx = (mins.x + maxs.x) * 0.5f;
    float offy = (mins.y + maxs.y) * 0.5f;
    float offz = (mins.z + maxs.z) * 0.5f;
    ray.start[0] = a.x + offx; ray.start[1] = a.y + offy; ray.start[2] = a.z + offz;
    ray.startOffset[0] = -offx; ray.startOffset[1] = -offy; ray.startOffset[2] = -offz;
    ray.isRay = false;
    ray.isSwept = (ray.delta[0] != 0.0f || ray.delta[1] != 0.0f || ray.delta[2] != 0.0f);
    alignas(16) char tr[256] = {};
    __try {
        typedef void(__thiscall* TraceRayFn)(void*, const SoloRay&, unsigned int, void*, void*);
        auto traceRay = reinterpret_cast<TraceRayFn>((*reinterpret_cast<void***>(g_enginetrace))[5]);
        traceRay(g_enginetrace, ray, mask, filter, tr);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
    const float* endp = reinterpret_cast<const float*>(tr + 12);
    const float* norm = reinterpret_cast<const float*>(tr + 24);
    out->frac = *reinterpret_cast<const float*>(tr + 44);
    out->startsolid = (tr[55] != 0);
    out->hit = (out->frac < 1.0f) || out->startsolid;
    out->endpos = { endp[0], endp[1], endp[2] };
    out->normal = { norm[0], norm[1], norm[2] };
    out->onBridge = false;
    return true;
}

static const void* GetPaintWorldSafe() {
    if (!g_engine || !g_modelInfo || !g_memAlloc || !g_enginetrace) return nullptr;
    __try {
        using HasPaintmapFn = bool(__thiscall*)(void*);
        auto hasPaintmap = reinterpret_cast<HasPaintmapFn>((*reinterpret_cast<void***>(g_engine))[129]);
        if (!hasPaintmap(g_engine)) return nullptr;
        using GetModelFn = const void*(__thiscall*)(void*, int);
        auto getModel = reinterpret_cast<GetModelFn>((*reinterpret_cast<void***>(g_modelInfo))[1]);
        return getModel(g_modelInfo, 1);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return nullptr;
    }
}

static unsigned int ProbeFloorGelSafe(const void* world, const Vec& pos, bool preferBridge, PaintPowers* powers) {
    if (!g_enginetrace || !g_engine || !g_memAlloc) return 0;
    const float p[3] = { pos.x, pos.y, pos.z };
    const float axis[3] = { 0.0f, 0.0f, 1.0f };
    __try {
        unsigned int gel = 0;
        if (preferBridge) {
            gel = GelOnBridge(p, axis);
            if (!gel && world) gel = GelOnWorld(world, p, axis, *powers);
        } else {
            if (world) gel = GelOnWorld(world, p, axis, *powers);
            if (!gel) gel = GelOnBridge(p, axis);
        }
        return gel;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 0;
    }
}

static void FreePaintPowersSafe(PaintPowers* powers) {
    if (!powers || !powers->data || !g_memAlloc) return;
    __try {
        using FreeFn = void(__thiscall*)(void*, void*);
        auto freeMemory = reinterpret_cast<FreeFn>((*reinterpret_cast<void***>(g_memAlloc))[5]);
        freeMemory(g_memAlloc, powers->data);
    } __except (EXCEPTION_EXECUTE_HANDLER) {}
    powers->data = nullptr;
    powers->size = 0;
    powers->allocated = 0;
}

// ---- Scene data structures sent by VScript ----

struct Aabb {
    Vec mins, maxs;
};

struct BlockedSpot {
    Vec pos;
    float r = 40.0f;
    bool column = false;
};

struct FloorHole {
    Vec o, l, u;
};

struct ObstacleObb {
    Vec o, f, l, u, mins, maxs;
    Vec lo, hi; // world-space AABB
};

struct MapFace {
    Vec c, n;
    std::vector<Vec> pts;
    float minx = 0, maxx = 0, miny = 0, maxy = 0, zmin = 0, zmax = 0;
};

struct PortalEdge {
    int idx = -1;
    Vec entry, exit;
    bool isFloor = false;
    bool entryOnBridge = false;
    bool isFlight = false;
    Vec po, nf; // portal origin and forward normal (for wall portal lanes)
    float costToGoal = 0.0f;
};

// A fixed jump the script has checked (a painted wall jump): from within `reach` of `launch`, one move to `land`.
struct JumpEdge {
    int idx = -1;
    WpType type = WP_WALLJUMP;
    Vec launch, land;
    float cost = 360.0f;
    float reach = 32.0f;
};

// A propulsion runway run (propulsion.nut SoloPropulsionRunway / SoloPropulsionLandings): from the take-off node along
// `dir` to the lip, then the flight. `paint` has the speed bit (2 << i*2) of each painted runway sample.
struct PropRun {
    Vec takeoff, dir, lip;
    float length = 0.0f, slope = 0.0f, horizontal = 0.0f;
    unsigned int paint = 0;
};

// A long jump (longjump.nut SoloLongjumpLandings): the run from `start` along `dir` over `cells` strip cells (the
// cells counted back from the bounce cell `blue`; bit k-1 of the gap masks marks a bare one), the bounce, the flight.
struct LongJump {
    Vec start, dir, blue;
    float orange = 0.0f, h = 0.0f, flight = 0.0f;
    int cells = 0;
    unsigned int gapLo = 0, gapHi = 0;
};

struct FunnelSeg {
    int entIdx = 0;
    Vec s, f;
    float len = 0.0f;
};

struct FunnelExit {
    int edgeIdx = -1;
    float along = 0.0f;
    Vec F;
    float qz = 0.0f;
};

struct FunnelXfer {
    int edgeIdx = -1;
    float fromAlong = 0.0f;
    float toAlong = 0.0f;
    float d = 0.0f;
    float exitAlong = 0.0f;
    Vec F;
    float qz = 0.0f;
};

struct FunnelChain {
    std::vector<FunnelSeg> segs;
    std::vector<FunnelExit> exits;
    std::vector<FunnelXfer> xfers;
};

struct FloorSpan {
    float zTop = 0.0f;
    float zBot = 0.0f;
    float z = 0.0f;
    bool hit = false;
    bool onBridge = false;
};

struct PathNode {
    int64_t key = 0;
    Vec pos;
    float g = 0.0f;
    float f = 0.0f;
    int prev = -1;
    WpType type = WP_WALK;
    int refIdx = -1; // portal idx or funnelEdge idx
    bool closed = false;
    bool onBridge = false;
    // gel metadata (WP_GEL only)
    Vec gelTakeoff;
    float gelDelay = 0.0f;
    bool gelFromBridge = false;
    bool gelRebound = false;   // WP_GEL: the body comes down onto the take-off gel from a fall and rebounds
    // > 0: the body comes down here onto repulsion gel at this speed (a fall off a funnel) and is thrown back up - it
    // never stands here, so the node only goes on as the rebound (ExpandRebound)
    float fallVz = 0.0f;
    bool funnelGel = false;    // WP_FUNNEL: got into the beam with a jump on repulsion gel (report 63)
};

struct HeapEntry {
    float f;
    int nodeIdx;
};

struct OutWp {
    WpType type = WP_WALK;
    Vec pos;
    int refIdx = -1;
    bool hasLane = false;
    float lane = 0.0f;
    float arrive = 0.0f;
    bool speed = false; // on speed paint (only with preferSpeed)
    Vec gelTakeoff;
    float gelDelay = 0.0f;
    bool gelFromBridge = false;
    bool gelRebound = false;
    bool funnelGel = false;
};

struct SearchState {
    int id = 0;
    bool building = false;
    bool running = false;
    Vec from, goal;
    int maxNodes = 3000;
    // debug: log leap rejections near dbgAt (solo_path_dbg x y r); r 0 = off
    Vec dbgAt;
    float dbgR = 0.0f;
    int dbgLeft = 0;
    bool enableGel = false;
    bool preferSpeed = false;
    bool nativeJump = true;
    bool hasGuide = false;
    Vec guidePos;
    float guideCost = 0.0f;
    bool keepStartOnPartial = false;
    bool hasInFunnel = false;
    int inFunnelChain = -1;
    float inFunnelAlong = 0.0f;

    std::vector<void*> skipPtrs;
    std::vector<Aabb> hazards;
    std::vector<Aabb> plates;
    std::vector<BlockedSpot> blocked;
    std::vector<FloorHole> holes;
    std::vector<ObstacleObb> obstacles;
    std::vector<MapFace> mapFaces;
    std::vector<PortalEdge> portals;
    std::vector<JumpEdge> jumps;
    std::vector<FunnelChain> funnels;
    std::vector<FunnelSeg> allFsegs;

    // A* runtime state
    std::vector<PathNode> nodes;
    std::vector<HeapEntry> open;
    std::unordered_map<int64_t, int> nodeByKey;
    std::unordered_map<uint64_t, std::vector<FloorSpan>> floorCache;
    std::unordered_map<int64_t, float> wallCostCache;
    std::unordered_map<int64_t, unsigned int> gelCache;
    std::unordered_map<int64_t, unsigned int> paintCache;
    std::vector<PropRun> propRuns;
    std::vector<LongJump> longJumps;
    // speed paint patches found by SurveySpeedPaint: hint points of each patch, and per patch its exit toward the goal
    struct SpeedBlob { int first = 0, count = 0; Vec exit; float rest = 0.0f; };
    std::vector<Vec> speedHints;
    std::vector<SpeedBlob> speedBlobs;
    int expanded = 0;
    int nearestIdx = 0;
    float nearestDist = 1e30f;
    double elapsedMs = 0.0;
    const void* paintWorld = nullptr;
    PaintPowers paintPowers = {};
    PathSkipFilter filter;

    void Reset() {
        FreePaintPowersSafe(&paintPowers);
        id = 0;
        building = false;
        running = false;
        enableGel = false;
        preferSpeed = false;
        nativeJump = true;
        hasGuide = false;
        keepStartOnPartial = false;
        hasInFunnel = false;
        inFunnelChain = -1;
        inFunnelAlong = 0.0f;
        skipPtrs.clear();
        hazards.clear();
        plates.clear();
        blocked.clear();
        holes.clear();
        obstacles.clear();
        mapFaces.clear();
        portals.clear();
        jumps.clear();
        funnels.clear();
        allFsegs.clear();
        nodes.clear();
        open.clear();
        nodeByKey.clear();
        floorCache.clear();
        wallCostCache.clear();
        gelCache.clear();
        paintCache.clear();
        propRuns.clear();
        longJumps.clear();
        speedHints.clear();
        speedBlobs.clear();
        expanded = 0;
        nearestIdx = 0;
        nearestDist = 1e30f;
        elapsedMs = 0.0;
        paintWorld = nullptr;
    }

    inline float JumpSpeed() const { return nativeJump ? 217.0f : 240.0f; }

    inline TraceRes Trace(const Vec& a, const Vec& b) {
        TraceRes r;
        RawTraceRay(a, b, MASK_PATH, &filter, &r);
        return r;
    }

    inline TraceRes TraceHull(const Vec& a, const Vec& b, const Vec& mins, const Vec& maxs) {
        TraceRes r;
        RawTraceHull(a, b, mins, maxs, MASK_PATH, &filter, &r);
        return r;
    }

    static bool InPoly2D(const std::vector<Vec>& pts, float x, float y) {
        bool pos = false, neg = false;
        size_t m = pts.size();
        for (size_t i = 0; i < m; ++i) {
            const Vec& a = pts[i];
            const Vec& b = pts[(i + 1) % m];
            float c = (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x);
            if (c > 0.01f) pos = true;
            else if (c < -0.01f) neg = true;
            if (pos && neg) return false;
        }
        return true;
    }

    bool MapFaceFloorZ(float x, float y, float hi, float lo, float& outZ) const {
        if (mapFaces.empty()) return false;
        bool found = false;
        float bestZ = lo;
        for (const auto& fc : mapFaces) {
            if (x < fc.minx || x > fc.maxx || y < fc.miny || y > fc.maxy || fc.zmin > hi || fc.zmax <= lo) continue;
            if (fabsf(fc.n.z) < 0.001f) continue;
            float z = fc.c.z - (fc.n.x * (x - fc.c.x) + fc.n.y * (y - fc.c.y)) / fc.n.z;
            if (z > hi || z <= lo || (found && z <= bestZ)) continue;
            if (!fc.pts.empty() && !InPoly2D(fc.pts, x, y)) continue;
            bestZ = z;
            found = true;
        }
        if (found) outZ = bestZ;
        return found;
    }

    bool FindFloor(float x, float y, float zTop, float zBot, Vec& outPos, bool& outOnBridge, bool useCache = true) {
        uint64_t ck = 0;
        if (useCache) {
            ck = FloorCacheKey(x, y);
            auto it = floorCache.find(ck);
            if (it != floorCache.end()) {
                for (const auto& sp : it->second) {
                    if (sp.hit) {
                        if (zTop >= sp.z && zTop <= sp.zTop && zBot < sp.z) {
                            outPos = { x, y, sp.z };
                            outOnBridge = sp.onBridge;
                            return true;
                        }
                    } else {
                        if (zTop <= sp.zTop && zBot >= sp.zBot) return false;
                    }
                }
            }
        }

        TraceRes tr = Trace({ x, y, zTop }, { x, y, zBot });
        bool hasF = false;
        Vec f;
        bool onBridge = false;
        if (tr.hit && !tr.startsolid && tr.frac > 0.0005f && tr.normal.z >= 0.65f) {
            hasF = true;
            f = tr.endpos;
            onBridge = tr.onBridge;
        }

        float mz = 0.0f;
        if (MapFaceFloorZ(x, y, zTop, hasF ? f.z + 0.5f : zBot, mz)) {
            hasF = true;
            f = { x, y, mz };
            onBridge = false;
        }

        if (hasF) {
            TraceRes up = Trace({ f.x, f.y, f.z + 2.0f }, { f.x, f.y, f.z + HEAD + 8.0f });
            if (up.hit) hasF = false;
        }

        if (useCache) {
            auto& spans = floorCache[ck];
            if (spans.size() < 6) {
                FloorSpan sp;
                sp.zTop = zTop;
                sp.zBot = zBot;
                sp.hit = hasF;
                sp.z = hasF ? f.z : 0.0f;
                sp.onBridge = onBridge;
                spans.push_back(sp);
            }
        }

        if (!hasF) return false;
        outPos = f;
        outOnBridge = onBridge;
        return true;
    }

    bool InHazard(const Vec& p) const {
        for (const auto& h : hazards) {
            if (p.x > h.mins.x && p.x < h.maxs.x && p.y > h.mins.y && p.y < h.maxs.y &&
                p.z > h.mins.z - 16.0f && p.z < h.maxs.z) return true;
        }
        for (const auto& b : blocked) {
            if (FlatLenSq(p - b.pos) < b.r * b.r &&
                (fabsf(p.z - b.pos.z) < 96.0f || (b.column && p.z < b.pos.z))) return true;
        }
        return false;
    }

    bool InPlateZone(const Vec& p) const {
        for (const auto& h : plates) {
            if (p.x > h.mins.x && p.x < h.maxs.x && p.y > h.mins.y && p.y < h.maxs.y &&
                p.z > h.mins.z && p.z < h.maxs.z) return true;
        }
        return false;
    }

    bool CrossesPlateZone(const Vec& a, const Vec& b) const {
        if (plates.empty()) return false;
        int n = (int)(FlatLen(b - a) / 8.0f) + 1;
        bool leaving = InPlateZone(a);
        Vec d = b - a;
        for (int i = 1; i <= n; ++i) {
            bool inside = InPlateZone(a + d * ((float)i / (float)n));
            if (!inside) leaving = false;
            else if (!leaving) return true;
        }
        return false;
    }

    bool InFloorHole(const Vec& f) const {
        for (const auto& h : holes) {
            Vec d = f - h.o;
            if (fabsf(d.z) > 12.0f) continue;
            if (fabsf(Dot(d, h.l)) < 28.0f && fabsf(Dot(d, h.u)) < PORTAL_HALF_H - 4.0f) return true;
        }
        return false;
    }

    bool InObstacle(const Vec& p) const {
        for (const auto& b : obstacles) {
            if (p.x < b.lo.x || p.x > b.hi.x || p.y < b.lo.y || p.y > b.hi.y || p.z < b.lo.z || p.z > b.hi.z) continue;
            Vec d = p - b.o;
            float x = Dot(d, b.f), y = Dot(d, b.l), z = Dot(d, b.u);
            if (x > b.mins.x && x < b.maxs.x && y > b.mins.y && y < b.maxs.y && z > b.mins.z && z < b.maxs.z) return true;
        }
        return false;
    }

    bool SegmentBlocked(const Vec& a, const Vec& b) const {
        if (obstacles.empty()) return false;
        float lx = a.x < b.x ? a.x : b.x, hx = a.x < b.x ? b.x : a.x;
        float ly = a.y < b.y ? a.y : b.y, hy = a.y < b.y ? b.y : a.y;
        float lz = a.z < b.z ? a.z : b.z, hz = a.z < b.z ? b.z : a.z;
        bool any = false;
        for (const auto& o : obstacles) {
            if (!(hx < o.lo.x || lx > o.hi.x || hy < o.lo.y || ly > o.hi.y || hz < o.lo.z || lz > o.hi.z)) {
                any = true;
                break;
            }
        }
        if (!any) return false;
        Vec d = b - a;
        float len = Len(d);
        int n = (int)(len / 8.0f) + 1;
        bool leaving = true;
        for (int i = 0; i <= n; ++i) {
            Vec p = a + d * ((float)i / (float)n);
            if (!InObstacle(p)) { leaving = false; continue; }
            if (leaving && len * (float)i / (float)n <= 12.0f) continue;
            return true;
        }
        return false;
    }

    bool CrossesFunnel(const Vec& a, const Vec& b) const {
        if (allFsegs.empty()) return false;
        Vec d = b - a;
        for (int k = 0; k <= 4; ++k) {
            Vec p = a + d * (k * 0.25f) + Vec{ 0.0f, 0.0f, 36.0f };
            for (const auto& sg : allFsegs) {
                float al = Dot(p - sg.s, sg.f);
                if (al < 0.0f || al > sg.len) continue;
                if (LenSq(p - (sg.s + sg.f * al)) < (FUNNEL_R - 4.0f) * (FUNNEL_R - 4.0f)) return true;
            }
        }
        return false;
    }

    bool ClearBetweenW(const Vec& a, const Vec& b, float lift, float half) {
        Vec d = Flat(b - a);
        float dl = Len(d);
        if (dl < 0.1f) return true;
        Vec sn = Norm({ -d.y, d.x, 0.0f });
        float zk = a.z + (lift > KNEE ? lift : KNEE);
        float zh = a.z + HEAD;
        const float zs2[2] = { zk, zh };
        for (float z : zs2) {
            Vec p0 = { a.x, a.y, z }, p1 = { b.x, b.y, z };
            if (Trace(p0, p1).hit) return false;
            if (SegmentBlocked(p0, p1)) return false;
        }
        bool wide = half > HALF;
        float offs[4] = { half, -half, half * 0.5f, -half * 0.5f };
        int offCount = wide ? 4 : 2;
        int zCount = wide ? 2 : 1;
        Vec trim = {};
        if (wide) {
            float tl = dl / 3.0f;
            trim = (d * (1.0f / dl)) * (tl < 16.0f ? tl : 16.0f);
        }
        for (int oi = 0; oi < offCount; ++oi) {
            Vec s = sn * offs[oi];
            float x0 = a.x + s.x + trim.x, y0 = a.y + s.y + trim.y;
            float x1 = b.x + s.x - trim.x, y1 = b.y + s.y - trim.y;
            for (int zi = 0; zi < zCount; ++zi) {
                float z = zs2[zi];
                if (Trace({ x0, y0, z }, { x1, y1, z }).hit) return false;
            }
        }
        return true;
    }

    inline bool ClearBetween(const Vec& a, const Vec& b, float lift) {
        return ClearBetweenW(a, b, lift, HALF);
    }

    bool WalkableW(const Vec& a, const Vec& b, float half) {
        float len = FlatLen(b - a);
        if (!ClearBetweenW(a, b, 0.0f, half)) return false;
        if (CrossesPlateZone(a, b)) return false;
        int n = (int)(len / 16.0f);
        float prevZ = a.z;
        Vec d = b - a;
        for (int i = 1; i <= n; ++i) {
            Vec p = a + d * ((float)i / (float)(n + 1));
            Vec f; bool ob = false;
            if (!FindFloor(p.x, p.y, prevZ + STEP_UP + 2.0f, prevZ - STEP_UP - 2.0f, f, ob, false)) return false;
            if (InHazard(f)) return false;
            if (!holes.empty() && InFloorHole(f)) return false;
            prevZ = f.z;
        }
        return fabsf(b.z - prevZ) <= STEP_UP + 2.0f;
    }

    bool DropRoom(const Vec& p, const Vec& f) {
        static constexpr Vec roomDirs[8] = {
            { 18, 0, 0 }, { -18, 0, 0 }, { 0, 18, 0 }, { 0, -18, 0 },
            { 17, 17, 0 }, { -17, 17, 0 }, { 17, -17, 0 }, { -17, -17, 0 }
        };
        const float zs[2] = { p.z + KNEE, p.z + HEAD };
        for (float z : zs) {
            Vec c = { f.x, f.y, z };
            for (const auto& d : roomDirs) {
                if (Trace(c, c + d).hit) return false;
            }
        }
        // Check that the player's 32x32 hull can actually clear the upper ledge (e.g. a narrow gap
        // between a light bridge and a wall) and descend below it. If f is still within 16u of the
        // lip, slide horizontally past f along p->f (stopping at any wall) and test dropping there.
        static constexpr Vec mins = { -16.5f, -16.5f, 0.0f };
        static constexpr Vec maxs = {  16.5f,  16.5f, 60.0f };
        const float startZ = p.z + 6.0f;
        const float dropZ = p.z - STEP_UP - 4.0f;
        const float clearZ = p.z - STEP_UP + 1.0f;

        TraceRes tr = TraceHull({ f.x, f.y, startZ }, { f.x, f.y, dropZ }, mins, maxs);
        if (!tr.startsolid && (!tr.hit || tr.endpos.z < clearZ)) return true;

        Vec dir = FlatNorm(f - p);
        if (LenSq(dir) < 0.25f) return false;
        const float maxSlide = 26.0f;
        TraceRes slide = TraceHull({ f.x, f.y, startZ }, { f.x + dir.x * maxSlide, f.y + dir.y * maxSlide, startZ }, mins, maxs);
        if (slide.startsolid) return false;
        const float reach = maxSlide * slide.frac;
        if (reach < 1.0f) return false;

        static constexpr float steps[3] = { 10.0f, 18.0f, 26.0f };
        for (float d : steps) {
            float dist = d < reach ? d : reach;
            Vec q = { f.x + dir.x * dist, f.y + dir.y * dist, startZ };
            TraceRes drop = TraceHull(q, { q.x, q.y, dropZ }, mins, maxs);
            if (!drop.startsolid && (!drop.hit || drop.endpos.z < clearZ)) return true;
            if (dist >= reach) break;
        }
        return false;
    }

    float WallCost(int64_t key, const Vec& pos) {
        auto it = wallCostCache.find(key);
        if (it != wallCostCache.end()) return it->second;
        Vec base = { pos.x, pos.y, pos.z + KNEE };
        float c = 0.0f;
        for (const auto& d : DIRS) {
            TraceRes tr = Trace(base, base + d * WALL_CLEAR);
            if (tr.hit) c += (1.0f - tr.frac) * WALL_CLEAR * 1.5f;
        }
        // a drop beside the cell (mp_coop_paint_speed_catch: the speed paint runs along the pit's lip, the path turned
        // a corner with the centre 1u from it, and the bot coming off the gel too fast slid over the edge and fell). The
        // same as a wall: keep the path a body's width or two back from an edge when there is room to.
        if (HasFloorNear(pos.x, pos.y, pos.z)) {
            for (int i = 0; i < 8; ++i) {
                const Vec& d = DIRS[i];
                if (!HasFloorNear(pos.x + d.x * LEDGE_NEAR, pos.y + d.y * LEDGE_NEAR, pos.z)) c += LEDGE_NEAR_COST;
                else if (i < 4 && !HasFloorNear(pos.x + d.x * LEDGE_FAR, pos.y + d.y * LEDGE_FAR, pos.z)) c += LEDGE_FAR_COST;
            }
        }
        wallCostCache[key] = c;
        return c;
    }

    // Floor (world or a brush entity's) within a step of z at x, y - one down trace, no headroom check.
    bool HasFloorNear(float x, float y, float z) {
        TraceRes tr = Trace({ x, y, z + STEP_UP }, { x, y, z - STEP_UP - 4.0f });
        if (tr.hit && !tr.startsolid && tr.normal.z >= 0.65f) return true;
        float mz = 0.0f;
        return MapFaceFloorZ(x, y, z + STEP_UP, z - STEP_UP - 4.0f, mz);
    }

    // Floor under both sides of the body all along a->b (a shortcut must not cut closer to a drop than half a body)
    bool FloorBeside(const Vec& a, const Vec& b, float side) {
        Vec d = Flat(b - a);
        float len = Len(d);
        if (len < 1.0f) return true;
        Vec sn = { -d.y / len, d.x / len, 0.0f };
        int n = (int)(len / 16.0f) + 1;
        for (int i = 1; i < n; ++i) {
            float t = (float)i / (float)n;
            Vec p = a + (b - a) * t;
            if (!HasFloorNear(p.x + sn.x * side, p.y + sn.y * side, p.z)) return false;
            if (!HasFloorNear(p.x - sn.x * side, p.y - sn.y * side, p.z)) return false;
        }
        return true;
    }

    void ComputePortalCosts() {
        for (auto& e : portals) e.costToGoal = PORTAL_COST + Len(goal - e.exit);
        for (size_t pass = 1; pass < portals.size(); ++pass) {
            bool changed = false;
            for (auto& e : portals) {
                for (const auto& next : portals) {
                    float cost = PORTAL_COST + Len(next.entry - e.exit) + next.costToGoal;
                    if (cost < e.costToGoal) { e.costToGoal = cost; changed = true; }
                }
            }
            if (!changed) break;
        }
    }

    float Estimate(const Vec& pos) const {
        float est = Len(goal - pos);
        if (hasGuide && pos.z <= guidePos.z + JUMP_UP) {
            est = Len(guidePos - pos) + guideCost;
        }
        for (const auto& e : portals) {
            float via = Len(e.entry - pos) + e.costToGoal;
            if (via < est) est = via;
        }
        // across a speed paint patch: walk to its nearest point, run to its exit toward the goal, walk on
        for (const auto& b : speedBlobs) {
            if (b.rest >= est) continue;
            float best = 1e30f;
            for (int i = b.first; i < b.first + b.count; ++i) {
                const Vec& s = speedHints[i];
                float c = Len(s - pos) + SPEED_WALK_COST * Len(b.exit - s);
                if (c < best) best = c;
            }
            if (best + b.rest < est) est = best + b.rest;
        }
        return est;
    }

    void HeapPush(float f, int nodeIdx) {
        open.push_back({ f, nodeIdx });
        size_t i = open.size() - 1;
        while (i > 0) {
            size_t pi = (i - 1) / 2;
            if (open[pi].f <= open[i].f) break;
            std::swap(open[pi], open[i]);
            i = pi;
        }
    }

    int HeapPop() {
        int top = open[0].nodeIdx;
        HeapEntry last = open.back();
        open.pop_back();
        if (!open.empty()) {
            open[0] = last;
            size_t i = 0, n = open.size();
            for (;;) {
                size_t l = 2 * i + 1, r = l + 1, m = i;
                if (l < n && open[l].f < open[m].f) m = l;
                if (r < n && open[r].f < open[m].f) m = r;
                if (m == i) break;
                std::swap(open[m], open[i]);
                i = m;
            }
        }
        return top;
    }

    void PushNode(int curIdx, const Vec& pos, float edgeCost, WpType type, int refIdx, bool onBridge,
                  const Vec* gelTakeoff = nullptr, float gelDelay = 0.0f, bool gelFromBridge = false, bool gelRebound = false,
                  bool funnelGel = false) {
        if (InHazard(pos)) return;
        const Vec& curPos = nodes[curIdx].pos;
        if (type != WP_PORTAL && type != WP_PORTAL_FLIGHT && type != WP_FUNNEL && type != WP_GEL && type != WP_PROPULSION &&
            type != WP_LONGJUMP) {
            if (CrossesFunnel(curPos, pos)) return;
        }
        if (type != WP_PORTAL && type != WP_PORTAL_FLIGHT && type != WP_FUNNEL) {
            if (CrossesPlateZone(curPos, pos)) return;
        }
        int64_t key = CellKey(pos);
        auto it = nodeByKey.find(key);
        if (it != nodeByKey.end() && nodes[it->second].closed) return;
        float g = nodes[curIdx].g + edgeCost + WallCost(key, pos);
        if (it != nodeByKey.end() && nodes[it->second].g <= g) return;

        float f = g + HEURISTIC_W * Estimate(pos);
        int idx = (int)nodes.size();
        PathNode n;
        n.key = key;
        n.pos = pos;
        n.g = g;
        n.f = f;
        n.prev = curIdx;
        n.type = type;
        n.refIdx = refIdx;
        n.onBridge = onBridge;
        if (gelTakeoff) {
            n.gelTakeoff = *gelTakeoff;
            n.gelDelay = gelDelay;
            n.gelFromBridge = gelFromBridge;
            n.gelRebound = gelRebound;
        }
        n.funnelGel = funnelGel;
        nodes.push_back(n);
        nodeByKey[key] = idx;
        HeapPush(f, idx);
    }

    void LeapDbg(const Vec& p, const Vec& c, int n, const char* why, float z, float z2 = -9999.0f) {
        if (dbgR <= 0.0f || dbgLeft <= 0 || FlatLenSq(p - dbgAt) > dbgR * dbgR) return;
        --dbgLeft;
        char b[200];
        if (z2 > -9998.0f)
            snprintf(b, sizeof(b), "leap dbg: (%.0f %.0f %.0f) n%d -> (%.0f %.0f) %s %.1f room %.1f", p.x, p.y, p.z, n, c.x, c.y, why, z, z2);
        else
            snprintf(b, sizeof(b), "leap dbg: (%.0f %.0f %.0f) n%d -> (%.0f %.0f) %s %.1f", p.x, p.y, p.z, n, c.x, c.y, why, z);
        Log(b);
    }

    void ExpandLeaps(int curIdx, const Vec& d, float stepLen, float gapZ) {
        Vec p = nodes[curIdx].pos;
        float vz = JumpSpeed();
        for (int n = 2; n <= 6; ++n) {
            Vec c = p + d * (stepLen * (float)n);
            Vec f; bool ob = false;
            if (!FindFloor(c.x, c.y, p.z + STEP_UP + 2.0f, p.z - MAX_DROP, f, ob)) { LeapDbg(p, c, n, "nofloor", 0); continue; }
            if (f.z < gapZ + JUMP_UP) { LeapDbg(p, c, n, "low", f.z); continue; }
            float h = p.z - f.z;
            float L = FlatLen(f - p);
            // The gap itself, edge to edge: the take-off floor runs on past p and the landing floor starts before f,
            // so the distance between the sampled cells (a multiple of 24 from p) overstated it by up to a cell on
            // each side. mp_coop_catapult_2: the bot on the light bridge, the ledge ~100u across at the same height -
            // the nearest landing sample was 144u out and "far", so it never jumped.
            float te = 0.0f, le = L;
            {
                Vec q; bool qb = false;
                for (float s = 4.0f; s < L; s += 4.0f) {
                    if (!FindFloor(p.x + d.x * s, p.y + d.y * s, p.z + STEP_UP, p.z - STEP_UP - 4.0f, q, qb, false)) break;
                    te = s;
                }
                for (float s = L - 4.0f; s > te; s -= 4.0f) {
                    if (!FindFloor(p.x + d.x * s, p.y + d.y * s, f.z + STEP_UP, f.z - STEP_UP - 4.0f, q, qb, false)) break;
                    le = s;
                }
            }
            float gap = le - te;
            if (gap < 0.0f) gap = 0.0f;
            // land a body-half past the landing edge (not on the far sample: air steering aims at the waypoint)
            float landS = le + HALF + 3.0f;
            if (landS < L) {
                Vec q; bool qb = false;
                if (FindFloor(p.x + d.x * landS, p.y + d.y * landS, f.z + STEP_UP, f.z - STEP_UP - 4.0f, q, qb, false) &&
                    fabsf(q.z - f.z) <= STEP_UP) {
                    f = q; ob = qb; L = landS; h = p.z - f.z;
                }
            }
            float walkR = h > 0.0f ? WALK_SPEED * sqrtf(2.0f * h / GRAVITY) : 0.0f;
            // headroom over the jump: the lowest ceiling from the take-off edge to the landing. A ceiling under the
            // jump's top cuts the rise short (the head bumps, the run keeps going) - it used to refuse the leap
            // outright (mp_coop_catapult_2: the low ceiling over the exit ledge beside the light bridge, a 65u gap)
            float rise = vz * vz / (2.0f * GRAVITY);
            float room = rise;
            for (float s = te; ; s += 12.0f) {
                if (s > L) s = L;
                Vec a = { p.x + d.x * s, p.y + d.y * s, p.z + 36.0f };
                TraceRes up = Trace(a, { a.x, a.y, p.z + BODY_H + rise + 4.0f });
                if (!up.startsolid && up.hit) {
                    float r = up.endpos.z - (p.z + BODY_H);
                    if (r < room) room = r;
                }
                if (s >= L) break;
            }
            float tj = -1.0f;
            float needUp = h < 0.0f ? -h + 4.0f : 0.0f;
            if (room >= rise) {
                float hh = h < -JUMP_UP ? -JUMP_UP : h;
                tj = (vz + sqrtf(vz * vz + 2.0f * GRAVITY * hh)) / GRAVITY;
            } else if (room >= needUp && room >= 6.0f) {
                float t1 = (vz - sqrtf(vz * vz - 2.0f * GRAVITY * room)) / GRAVITY;
                tj = t1 + sqrtf(2.0f * (room + h) / GRAVITY);
            }
            float jumpR = tj > 0.0f ? WALK_SPEED * tj : 0.0f;
            // walking off, the body falls once its box clears the edge; a leap jump leaves 18u before it (bot.nut
            // "jump at the edge", after a run-up) and stands once its box (16u half) is over the landing floor - the
            // centre flies about gap + 2; 0.95 and 6u leave room for the 4u edge sampling and a late jump
            bool needJump = walkR * 0.8f < gap + 16.0f;
            if (needJump && tj < 0.0f) { LeapDbg(p, c, n, "head", gap, room); continue; }
            if (needJump && jumpR * 0.95f < gap + 6.0f) { LeapDbg(p, c, n, "far", gap, room); continue; }
            if (!ClearBetween(p, f, h < 0.0f ? -h + 4.0f : 0.0f)) { LeapDbg(p, c, n, "blocked", f.z); continue; }
            LeapDbg(p, c, n, InHazard(f) ? "OK-but-hazard" : "OK", gap, room);
            PushNode(curIdx, f, L + 30.0f + (needJump ? 20.0f : 0.0f), needJump ? WP_LEAPJUMP : WP_LEAP, -1, ob);
            return;
        }
    }

    // jump: how far over the body's centre the axis can be jumped into (FUNNEL_GEL_JUMP standing on repulsion gel)
    bool FunnelEntry(const FunnelChain& fc, const Vec& p, float& outAlong, float jump = FUNNEL_JUMP) {
        Vec c = p + Vec{ 0.0f, 0.0f, 36.0f };
        float base = 0.0f;
        bool hasBest = false;
        float best = 0.0f;
        for (const auto& sg : fc.segs) {
            float raw = Dot(c - sg.s, sg.f);
            float a = raw < 0.0f ? 0.0f : (raw > sg.len ? sg.len : raw);
            Vec A = sg.s + sg.f * a;
            Vec v = A - c;
            float h = FlatLen(v);
            bool beside = (raw >= 16.0f && raw <= sg.len - 16.0f);
            bool ok = beside && (Len(v) < FUNNEL_R + 12.0f || (h < FUNNEL_R - 8.0f && v.z > 0.0f && v.z < jump));
            if (ok) {
                float cl = a < 8.0f ? 8.0f : (a > sg.len - 8.0f ? sg.len - 8.0f : a);
                Vec in8 = sg.s + sg.f * cl;
                if (Trace(c, in8).hit) ok = false;
            }
            if (!ok && beside && h >= FUNNEL_R - 8.0f && h < FUNNEL_R - 8.0f + CELL && v.z >= -24.0f && v.z < FUNNEL_JUMP) {
                Vec q = p + FlatNorm(v) * (h - (FUNNEL_R - 9.0f));
                Vec f; bool ob = false;
                if (FindFloor(q.x, q.y, p.z + STEP_UP + 2.0f, p.z - STEP_UP - 2.0f, f, ob, false) &&
                    !InHazard(f) && WalkableW(p, f, HALF)) {
                    Vec delta = A - (f + Vec{ 0.0f, 0.0f, 36.0f });
                    ok = delta.z >= -24.0f && delta.z < FUNNEL_JUMP && !Trace(f + Vec{ 0.0f, 0.0f, 36.0f }, A).hit;
                }
            }
            // (not from behind its start: the wall it comes out of - funnel.nut, report 63)
            if (!ok && raw > -8.0f && v.z < 0.0f && v.z > -FUNNEL_DROP && h < FUNNEL_R + 40.0f) {
                Vec dummy; bool dob = false;
                if (!FindFloor(A.x, A.y, c.z - 30.0f, A.z + FUNNEL_R, dummy, dob)) ok = true;
            }
            if (!ok && beside && v.z < 16.0f && v.z > -FUNNEL_DROP && h >= FUNNEL_R + 40.0f && h < FUNNEL_R + 160.0f) {
                Vec dummy; bool dob = false;
                if (!FindFloor(A.x, A.y, c.z - 30.0f, A.z + FUNNEL_R, dummy, dob)) {
                    Vec over = { A.x, A.y, c.z + 24.0f };
                    if (!Trace(c + Vec{ 0.0f, 0.0f, 24.0f }, over).hit && !Trace(over, A).hit) ok = true;
                }
            }
            if (ok && (!hasBest || base + a < best)) {
                best = base + a;
                hasBest = true;
            }
            base += sg.len;
        }
        if (hasBest) outAlong = best;
        return hasBest;
    }

    // the point on the chain's axis this far along it (funnel.nut SoloFunnelPoint)
    static Vec ChainPoint(const FunnelChain& fc, float along) {
        for (const auto& sg : fc.segs) {
            if (along <= sg.len) return sg.s + sg.f * (along < 0.0f ? 0.0f : along);
            along -= sg.len;
        }
        const auto& last = fc.segs.back();
        return last.s + last.f * last.len;
    }

    void ExpandFunnels(int curIdx) {
        if (funnels.empty()) return;
        const Vec curPos = nodes[curIdx].pos;
        bool isStart = (nodes[curIdx].prev == -1);
        for (size_t ci = 0; ci < funnels.size(); ++ci) {
            const auto& fc = funnels[ci];
            if (fc.segs.empty()) continue;
            bool inside = isStart && hasInFunnel && (int)ci == inFunnelChain;
            float a0 = 0.0f;
            bool hasA0 = false, gelIn = false;
            if (inside) {
                a0 = inFunnelAlong;
                hasA0 = true;
            } else if (!fc.exits.empty() && FlatLen(curPos - fc.segs[0].s) < 4000.0f) {
                hasA0 = FunnelEntry(fc, curPos, a0);
                // too high for a jump: from repulsion gel, the bounce reaches higher (report 63: a level beam 284u over
                // the centre of a body on gel - the player jumped in from there; the bot found no way into it)
                if (!hasA0 && enableGel && (NodeGel(curIdx) & 1u) && FunnelEntry(fc, curPos, a0, FUNNEL_GEL_JUMP)) {
                    hasA0 = true;
                    gelIn = true;
                }
            }
            if (!hasA0) continue;
            float minAlong = a0 + (inside ? -320.0f : 16.0f);
            // the way over to the axis and from it out to the floor count too: a beam passing beside a walkway (report 60:
            // a vertical beam 130u off a light bridge) was a 45-cost hop across 260u of the bridge, and the bot took it
            float inCost = inside ? 0.0f : FlatLen(curPos - ChainPoint(fc, a0)) + (gelIn ? 60.0f : 0.0f);
            for (const auto& x : fc.exits) {
                if (x.along < minAlong) continue;
                float ride = x.along - a0;
                float cost = (ride >= 0.0f ? ride * 0.8f : -ride * 2.0f) + 40.0f + (x.qz - x.F.z) * 0.05f +
                    inCost + FlatLen(x.F - ChainPoint(fc, x.along));
                PushNode(curIdx, x.F, cost, WP_FUNNEL, x.edgeIdx, false, nullptr, 0.0f, false, false, gelIn);
                if (enableGel) FunnelGelLandings(curIdx, fc, x, cost, gelIn);
            }
            for (const auto& xf : fc.xfers) {
                if (xf.fromAlong < a0 + 16.0f) continue;
                if (xf.exitAlong < xf.toAlong + 16.0f) continue;
                float cost = (xf.fromAlong - a0) * 0.8f + xf.d + (xf.exitAlong - xf.toAlong) * 0.8f + 80.0f + inCost;
                PushNode(curIdx, xf.F, cost, WP_FUNNEL, xf.edgeIdx, false, nullptr, 0.0f, false, false, gelIn);
            }
        }
    }

    // Out of a funnel high up and down onto repulsion gel: the body comes back up as fast as it hit it (report 62: a
    // vertical beam's top, the gel on the floor beside it, the human on a ledge the rebound reaches - the search had only
    // the gel jumps walked onto, ~485 u/s, and found no way up). Landing spots: from the exit floor outward, as far as
    // the fall's air control carries the body (it leaves the beam moving out at ~130 u/s).
    static constexpr float REBOUND_FALL_MIN = 120.0f;   // a lower fall rebounds no higher than a gel jump
    static constexpr float REBOUND_FALL_HSPEED = 150.0f;
    static constexpr float REBOUND_KEEP = 0.95f;        // of the impact speed, planned (tick timing, the hull's edge)
    static constexpr float REBOUND_HSPEED = 230.0f;     // average sideways speed over the rebound flight
    void FunnelGelLandings(int curIdx, const FunnelChain& fc, const FunnelExit& x, float exitCost, bool gelIn) {
        if (x.qz - x.F.z < REBOUND_FALL_MIN) return;
        const Vec axis = ChainPoint(fc, x.along);
        const Vec out = FlatNorm(x.F - axis);
        if (Len(out) < 0.5f) return;
        const Vec side = Vec{ -out.y, out.x, 0.0f };
        const Vec q = Vec{ x.F.x, x.F.y, x.qz };
        const Vec dirs[3] = { out, Norm(out + side), Norm(out - side) };
        for (const Vec& d : dirs) {
            for (float r = 0.0f; r <= 360.0f; r += 24.0f) {
                Vec c = x.F + d * r;
                Vec f; bool fob = false;
                if (!FindFloor(c.x, c.y, x.qz - 2.0f, x.qz - MAX_DROP, f, fob)) continue;
                float h = x.qz - f.z;
                if (h < REBOUND_FALL_MIN) continue;
                float fall = FallTime(0.0f, h);
                if (FlatLen(f - q) > REBOUND_FALL_HSPEED * fall) break;
                if (InHazard(f) || (PaintAt(f, fob) & 1u) == 0) continue;
                const Vec a = q + Vec{ 0.0f, 0.0f, 36.0f }, b = f + Vec{ 0.0f, 0.0f, 36.0f };
                if (SegmentBlocked(a, b) || Trace(a, b).hit) continue;
                PushRebound(curIdx, f, exitCost + FlatLen(f - x.F) + 30.0f, x.edgeIdx, fob, sqrtf(2.0f * GRAVITY * h), gelIn);
            }
        }
    }

    // a node of its own beside the cell's walking one (another key): coming down onto the gel is not standing on it
    void PushRebound(int curIdx, const Vec& pos, float edgeCost, int refIdx, bool onBridge, float vz, bool funnelGel) {
        int64_t key = CellKey(pos) ^ (1LL << 60);
        auto it = nodeByKey.find(key);
        if (it != nodeByKey.end() && nodes[it->second].closed) return;
        float g = nodes[curIdx].g + edgeCost;
        if (it != nodeByKey.end() && nodes[it->second].g <= g) return;
        PathNode n;
        n.key = key;
        n.pos = pos;
        n.g = g;
        n.f = g + HEURISTIC_W * Estimate(pos);
        n.prev = curIdx;
        n.type = WP_FUNNEL;
        n.refIdx = refIdx;
        n.onBridge = onBridge;
        n.fallVz = vz;
        n.funnelGel = funnelGel;
        int idx = (int)nodes.size();
        nodes.push_back(n);
        nodeByKey[key] = idx;
        HeapPush(n.f, idx);
    }

    // the rebound off the gel: up as fast as the body came down, steered onto a floor higher up
    void ExpandRebound(int curIdx) {
        const Vec p = nodes[curIdx].pos;
        const bool fromBridge = nodes[curIdx].onBridge;
        const float vz = nodes[curIdx].fallVz * REBOUND_KEEP;
        const float ceiling = p.z + vz * vz / (2.0f * GRAVITY);
        for (const auto& dir : DIRS) {
            for (float distance = 48.0f; distance <= 576.0f; distance += 48.0f) {
                Vec q = p + dir * distance;
                Vec f; bool fob = false;
                if (!FindFloor(q.x, q.y, ceiling, p.z - 100.0f, f, fob)) continue;
                float rise = f.z - p.z;
                if (rise <= JUMP_UP) continue;   // (the same level: walked to from the gel's own node)
                int64_t fk = CellKey(f);
                auto fit = nodeByKey.find(fk);
                if (fit != nodeByKey.end() && nodes[fit->second].closed) continue;
                if (InHazard(f)) continue;
                float flight = FallTime(vz, -rise);
                if (flight <= 0.0f || distance > REBOUND_HSPEED * flight) continue;
                if (fit != nodeByKey.end() && nodes[fit->second].g <= nodes[curIdx].g + distance + 90.0f) continue;
                if (!GelArcClear(p, f, flight, 0.0f, vz)) continue;
                PushNode(curIdx, f, distance + 90.0f, WP_GEL, -1, fob, &p, 0.0f, fromBridge, true);
            }
        }
    }

    bool GelArcClear(const Vec& from, const Vec& to, float flight, float delay, float vz) {
        Vec delta = Flat(to - from);
        Vec dir = Norm(delta);
        Vec side = Vec{ -dir.y, dir.x, 0.0f } * HALF;
        Vec prev = from;
        for (int i = 1; i <= 12; ++i) {
            float t = flight * ((float)i / 12.0f);
            float frac = t <= delay ? 0.0f : (t - delay) / (flight - delay);
            Vec p = from + delta * frac + Vec{ 0.0f, 0.0f, vz * t - GRAVITY * t * t * 0.5f };
            if (InHazard(p) || CrossesFunnel(prev, p)) return false;
            const float zs[2] = { 4.0f, 68.0f };
            for (float z : zs) {
                Vec a = prev + Vec{ 0.0f, 0.0f, z };
                Vec b = p + Vec{ 0.0f, 0.0f, z };
                if (SegmentBlocked(a, b)) return false;
                if (Trace(a, b).hit || Trace(a + side, b + side).hit || Trace(a - side, b - side).hit) return false;
            }
            prev = p;
        }
        return true;
    }

    unsigned int NodeGel(int curIdx) {
        if (!enableGel) return 0;
        const int64_t key = nodes[curIdx].key;
        auto it = gelCache.find(key);
        if (it != gelCache.end()) return it->second;
        unsigned int gel = ProbeFloorGelSafe(paintWorld, nodes[curIdx].pos, nodes[curIdx].onBridge, &paintPowers);
        gelCache[key] = gel;
        return gel;
    }

    // paint at any floor point (runway samples), cached on a 4u grid
    unsigned int PaintAt(const Vec& p, bool onBridge) {
        int64_t k = ((int64_t)floorf(p.x * 0.25f + 0.5f) & 0xFFFFFLL) | (((int64_t)floorf(p.y * 0.25f + 0.5f) & 0xFFFFFLL) << 20) |
            (((int64_t)floorf(p.z * 0.25f + 0.5f) & 0xFFFFFLL) << 40) | (onBridge ? (1LL << 62) : 0);
        auto it = paintCache.find(k);
        if (it != paintCache.end()) return it->second;
        unsigned int gel = ProbeFloorGelSafe(paintWorld, p, onBridge, &paintPowers);
        paintCache[k] = gel;
        return gel;
    }

    // propulsion.nut SoloPropulsionFloor: the floor within 26u of z (world, entity floors and light bridges)
    bool PropFloor(const Vec& pos, float z, Vec& out, bool& onBridge) {
        return FindFloor(pos.x, pos.y, z + 26.0f, z - 26.0f, out, onBridge);
    }

    // A straight propulsion runway in each of the eight directions off a speed painted node, then the flight off its
    // lip (propulsion.nut SoloPropulsionRunway + SoloPropulsionLandings, which the script search used to do alone).
    void ExpandPropulsion(int curIdx) {
        const Vec from = nodes[curIdx].pos;
        const float toGoal = Len(goal - from);
        for (const auto& dir : DIRS) {
            Vec last = from;
            float distance = 0.0f;
            bool bad = false;
            for (; distance < 576.0f; distance += 24.0f) {
                Vec f; bool ob = false;
                if (!PropFloor(from + dir * (distance + 24.0f), last.z, f, ob)) break;
                if (fabsf(f.z - last.z) > STEP_UP || InHazard(f) || !ClearBetween(last, f, f.z - last.z) ||
                    CrossesFunnel(last, f)) { bad = true; break; }
                last = f;
            }
            if (bad || distance < 72.0f || distance >= 576.0f) continue;

            // the lip, then the launch a few units back so the body still has ground contact
            float lo = distance, hi = distance + 24.0f;
            for (int i = 0; i < 5; ++i) {
                float mid = (lo + hi) * 0.5f;
                Vec f; bool ob = false;
                if (PropFloor(from + dir * mid, last.z, f, ob)) lo = mid;
                else hi = mid;
            }
            float length = lo - 8.0f;
            Vec lip, back; bool lob = false, bob = false;
            if (!PropFloor(from + dir * length, last.z, lip, lob)) continue;
            if (!PropFloor(from + dir * (length - 32.0f), lip.z, back, bob)) continue;
            float slope = (lip.z - back.z) / 32.0f;
            if (slope < 0.16f) slope = 0.0f;

            // the speed built along the sampled runway (an unpainted sample brakes)
            int n = (int)ceilf(length / 32.0f);
            if (n > PROP_SAMPLES) n = PROP_SAMPLES;
            float step = length / (float)n, lastZ = from.z;
            float energy = WALK_SPEED * WALK_SPEED;
            const float floorE = energy, maxE = PROP_MAX * PROP_MAX;
            unsigned int paint = 0;
            bool ok = true;
            for (int i = 0; i < n; ++i) {
                Vec sp; bool sob = false;
                if (!PropFloor(from + dir * (((float)i + 0.5f) * step), lastZ, sp, sob)) { ok = false; break; }
                bool painted = (PaintAt(sp, sob) & 2u) != 0;
                if (painted) paint |= 2u << (i * 2);
                bool uphill = sp.z - lastZ > step * 0.12f;
                float accel = painted ? (uphill ? PROP_RAMP_ACCEL : PROP_ACCEL) : -150.0f;
                energy += 2.0f * accel * step;
                if (energy > maxE) energy = maxE;
                if (energy < floorE) energy = floorE;
                lastZ = sp.z;
            }
            if (!ok || paint == 0) continue;
            float speed = sqrtf(energy);
            float horizontal = speed / sqrtf(1.0f + slope * slope);
            float vz = slope > 0.0f ? horizontal * slope : JumpSpeed();
            if (horizontal < WALK_SPEED * 1.5f || (slope > 0.0f && vz < 140.0f)) continue;

            float above = lip.z + vz * vz / (2.0f * GRAVITY);
            float below = lip.z - 180.0f;
            float reachMax = horizontal * FallTime(vz, 180.0f);
            float alongGoal = Dot(Flat(goal - lip), dir);
            float dists[64];
            int dc = 0;
            dists[dc++] = alongGoal;
            for (float d = floorf(reachMax / 32.0f) * 32.0f; d >= 160.0f && dc < 64; d -= 32.0f) dists[dc++] = d;
            for (int di = 0; di < dc; ++di) {
                float d = dists[di];
                if (d < 144.0f || d > reachMax) continue;
                Vec q = lip + dir * d;
                Vec f; bool fob = false;
                if (!FindFloor(q.x, q.y, above, below, f, fob)) continue;
                int64_t fk = CellKey(f);
                auto fit = nodeByKey.find(fk);
                if (fit != nodeByKey.end() && nodes[fit->second].closed) continue;
                if (Len(f - goal) >= toGoal - CELL) continue;
                float flight = FallTime(vz, lip.z - f.z);
                if (flight <= 0.0f || d > horizontal * flight || d < 0.78f * horizontal * flight) continue;
                if (!GelArcClear(lip, f, flight, 0.0f, vz)) continue;
                PropRun run;
                run.takeoff = from;
                run.dir = dir;
                run.lip = lip;
                run.length = length;
                run.slope = slope;
                run.horizontal = horizontal;
                run.paint = paint;
                int ri = (int)propRuns.size();
                propRuns.push_back(run);
                // edge costs are walking distance; the boost makes the flight much faster than walking
                PushNode(curIdx, f, length * 0.65f + d * WALK_SPEED / horizontal + 60.0f, WP_PROPULSION, ri, fob);
                break;
            }
        }
    }

    // longjump.nut SoloLongjumpArcClear: the whole box (centre, sides, half sides, front corners) at the feet, waist
    // and head along the long, fast arc
    bool LongjumpArcClear(const Vec& from, const Vec& to, float flight, float vz) {
        Vec delta = Flat(to - from);
        Vec dir = FlatNorm(delta);
        Vec side = Vec{ -dir.y, dir.x, 0.0f } * HALF, front = dir * HALF;
        const Vec offs[8] = { Vec{}, side, side * -1.0f, side * 0.5f, side * -0.5f, front, front + side, front - side };
        Vec prev = from;
        const int steps = 24;
        for (int i = 1; i <= steps; ++i) {
            float t = flight * ((float)i / steps);
            Vec p = from + delta * ((float)i / steps) + Vec{ 0.0f, 0.0f, vz * t - GRAVITY * t * t * 0.5f };
            if (InHazard(p) || CrossesFunnel(prev, p)) return false;
            const float zs[3] = { 6.0f, 36.0f, 70.0f };
            for (float z : zs) {
                Vec a = prev + Vec{ 0.0f, 0.0f, z }, b = p + Vec{ 0.0f, 0.0f, z };
                if (z != 36.0f && SegmentBlocked(a, b)) return false;
                for (const auto& o : offs) if (Trace(a + o, b + o).hit) return false;
            }
            prev = p;
        }
        return true;
    }

    // Long jumps from this node (longjump.nut SoloLongjumpLandings, which the script search found only by walking onto
    // the bounce cells and probing the strip behind them a batch per round trip - 10 s in mp_coop_paint_longjump_intro).
    // Here the node is the run's start: along each direction the next cell must be speed paint, the strip goes on
    // (one bare cell at a time is still the same hand painted strip) and must end in bounce paint.
    void ExpandLongjumps(int curIdx, unsigned int gel) {
        const Vec from = nodes[curIdx].pos;
        const float toGoal = Len(goal - from);
        for (int di = 0; di < 8; ++di) {
            const Vec& dir = DIRS[di];
            float step = di < 4 ? CELL : CELL * 1.4142f;
            Vec last = from, blue;
            int orangeCells = (gel & 2u) ? 1 : 0, gap = 0, k = 1, lastOrange = 0;
            bool found = false;
            unsigned int gapBits[2] = { 0, 0 };
            for (; k <= LONGJUMP_CELLS; ++k) {
                Vec f; bool ob = false;
                if (!PropFloor(from + dir * (step * k), last.z, f, ob)) break;
                if (fabsf(f.z - last.z) > STEP_UP || InHazard(f)) break;
                unsigned int paint = PaintAt(f, ob);
                if (k == 1 && (paint & 2u) == 0) break;
                if (paint & 2u) { orangeCells++; gap = 0; lastOrange = k; }
                else if (paint & 1u) {
                    if (lastOrange == k - 1) { blue = f; found = true; }
                    break;
                } else {
                    if (++gap > 1) break;
                    gapBits[(k - 1) / 20] |= 1u << ((k - 1) % 20);
                }
                last = f;
            }
            if (!found) continue;
            // The run starts where the strip starts: a node in the middle of it (walked onto from the side) would run
            // only the rest and come off the bounce slower - mp_coop_paint_longjump_intro's bot joined the long strip
            // halfway, bounced at 522 u/s and fell 60u short. Behind the node (one bare cell is still the strip) there
            // must be no speed paint; the search then walks to the strip's real start.
            bool midStrip = false;
            {
                Vec b = from;
                for (int j = 1; j <= 2; ++j) {
                    Vec f; bool ob = false;
                    if (!PropFloor(from - dir * (step * j), b.z, f, ob) || fabsf(f.z - b.z) > STEP_UP) break;
                    unsigned int paint = PaintAt(f, ob);
                    if (paint & 2u) { midStrip = true; break; }
                    if (paint & 1u) break;
                    b = f;
                }
            }
            if (midStrip) continue;
            float orange = orangeCells * step;
            if (orange < LONGJUMP_MIN_ORANGE) continue;
            // the strip back from the bounce cell: cells k-1 .. 1, the bare ones marked (the node's own cell is the start)
            int cells = k - 1;
            unsigned int gapLo = 0, gapHi = 0;
            for (int j = 1; j <= cells; ++j) {
                int fwd = k - j;   // cell index counted from the node
                if (gapBits[(fwd - 1) / 20] & (1u << ((fwd - 1) % 20))) {
                    if (j <= 20) gapLo |= 1u << (j - 1); else gapHi |= 1u << (j - 21);
                }
            }
            // (the bot sets off from standing at the node's centre: the first cell only brings it up to walking speed -
            // counting it overestimated the launch, 543 planned against 522 flown)
            float run = orange - step;
            if (run < 0.0f) run = 0.0f;
            float e = WALK_SPEED * WALK_SPEED + 2.0f * PROP_ACCEL * run;
            if (e > PROP_MAX * PROP_MAX) e = PROP_MAX * PROP_MAX;
            float h = sqrtf(e), vz = LONGJUMP_VZ;
            Vec takeoff = blue - dir * (step * 0.5f);
            float above = takeoff.z + vz * vz / (2.0f * GRAVITY), below = takeoff.z - 400.0f;
            float reachMax = h * LONGJUMP_TRIM_HI * FallTime(vz, 400.0f);
            bool hasBest = false;
            Vec bestF;
            float bestD = 0.0f, bestFlight = 0.0f, bestScore = 0.0f;
            for (float d = floorf(reachMax / 16.0f) * 16.0f; d >= 144.0f; d -= 16.0f) {
                Vec q = takeoff + dir * d;
                Vec f; bool fob = false;
                if (!FindFloor(q.x, q.y, above, below, f, fob)) continue;
                int64_t fk = CellKey(f);
                auto fit = nodeByKey.find(fk);
                if (fit != nodeByKey.end() && nodes[fit->second].closed) continue;
                if (InHazard(f)) continue;
                float flight = FallTime(vz, takeoff.z - f.z);
                if (flight <= 0.0f) continue;
                float natural = h * flight;
                if (d > natural * LONGJUMP_TRIM_HI || d < natural * LONGJUMP_TRIM_LO) continue;
                float score = fabsf(d - natural) + Len(f - goal) * 0.25f;
                if (hasBest && score >= bestScore) continue;
                // room for the whole body on both sides of the landing point along the flight
                bool inside = true;
                const float os[2] = { -40.0f, 24.0f };
                for (float o : os) {
                    Vec g; bool gob = false;
                    if (!FindFloor(f.x + dir.x * o, f.y + dir.y * o, f.z + STEP_UP, f.z - STEP_UP, g, gob, false)) inside = false;
                }
                if (!inside) continue;
                // and across it: a narrow walkway's handrails must not be under the body's sides
                Vec waist = f + Vec{ 0.0f, 0.0f, 36.0f }, across = Vec{ -dir.y, dir.x, 0.0f } * (HALF + 6.0f);
                if (Trace(waist, waist + across).hit || Trace(waist, waist - across).hit) continue;
                if (WalkableW(blue, f, HALF)) continue;   // no gap: plain walking gets there
                if (!LongjumpArcClear(takeoff, f, flight, vz)) continue;
                hasBest = true;
                bestF = f; bestD = d; bestFlight = flight; bestScore = score;
            }
            if (!hasBest || Len(bestF - goal) >= Len(blue - goal) - CELL || Len(bestF - goal) >= toGoal - CELL) continue;
            LongJump lj;
            lj.start = from;
            lj.dir = dir;
            lj.blue = blue;
            lj.orange = orange;
            lj.h = h;
            lj.flight = bestFlight;
            lj.cells = cells;
            lj.gapLo = gapLo;
            lj.gapHi = gapHi;
            int li = (int)longJumps.size();
            longJumps.push_back(lj);
            Vec bf; bool bfob = false;
            FindFloor(bestF.x, bestF.y, bestF.z + 2.0f, bestF.z - 2.0f, bf, bfob, false);
            PushNode(curIdx, bestF, Len(blue - from) * 0.65f + bestD * WALK_SPEED / h + 60.0f, WP_LONGJUMP, li, bfob);
        }
    }

    void ExpandBounceGel(int curIdx, unsigned int gel) {
        const Vec p = nodes[curIdx].pos;
        const bool fromBridge = nodes[curIdx].onBridge;
        if ((gel & 1u) == 0) return;

        float ceiling = p.z + GEL_SPEED * GEL_SPEED / (2.0f * GRAVITY);
        static constexpr float bridgeDists[9] = { 48, 72, 96, 144, 180, 192, 216, 240, 264 };
        static constexpr float worldDists[7] = { 48, 72, 96, 144, 192, 240, 264 };
        const float* dists = fromBridge ? bridgeDists : worldDists;
        int dCount = fromBridge ? 9 : 7;

        for (const auto& dir : DIRS) {
            for (int di = 0; di < dCount; ++di) {
                float distance = dists[di];
                Vec q = p + dir * distance;
                Vec f; bool fob = false;
                if (!FindFloor(q.x, q.y, ceiling, p.z - 100.0f, f, fob)) continue;
                int64_t fk = CellKey(f);
                auto fit = nodeByKey.find(fk);
                if (fit != nodeByKey.end() && nodes[fit->second].closed) continue;
                if (InHazard(f)) continue;
                float rise = f.z - p.z;
                if (rise <= JUMP_UP && (distance < 144.0f || WalkableW(p, f, HALF))) continue;
                float flight = FallTime(GEL_SPEED, -rise);
                if (flight <= 0.0f) continue;
                float delay = rise > JUMP_UP ? (2.0f * GEL_SPEED / GRAVITY - flight + 0.05f) : 0.0f;
                if (fromBridge) {
                    float latest = flight - distance / (WALK_SPEED * 0.95f);
                    if (latest < 0.0f) continue;
                    if (delay > latest) delay = latest;
                }
                // the straight arc first, off the floor and off a bridge alike (a running jump onto the gel keeps its
                // speed - gel.nut SoloBotGelRunTick), the wait at the shelf's face only when that arc hits it (same as
                // SoloBounceLandings); a bridge also tries half the wait between
                float waits[3] = { 0.0f, delay, 0.0f };
                int wCount = delay > 0.0f ? 2 : 1;
                if (fromBridge && delay > 0.0f) { waits[1] = delay * 0.5f; waits[2] = delay; wCount = 3; }
                bool found = false;
                for (int wi = 0; wi < wCount; ++wi) {
                    float wait = waits[wi];
                    if (flight <= wait || distance > WALK_SPEED * (flight - wait)) continue;
                    if (!GelArcClear(p, f, flight, wait, GEL_SPEED)) continue;
                    PushNode(curIdx, f, distance + 90.0f, WP_GEL, -1, fob, &p, wait, fromBridge);
                    found = true;
                    break;
                }
                if (found) break;
            }
        }
    }

    void ExpandNode(int curIdx) {
        if (nodes[curIdx].fallVz > 0.0f) { ExpandRebound(curIdx); return; }
        const Vec p = nodes[curIdx].pos;
        const float walkScale = preferSpeed && (NodeGel(curIdx) & 2u) ? SPEED_WALK_COST : 1.0f;
        for (int i = 0; i < 8; ++i) {
            const Vec& d = DIRS[i];
            float stepLen = i < 4 ? CELL : CELL * 1.41421356f;
            Vec c = p + d * stepLen;
            Vec f; bool ob = false;
            if (!FindFloor(c.x, c.y, p.z + JUMP_UP + 4.0f, p.z - MAX_DROP, f, ob)) {
                ExpandLeaps(curIdx, d, stepLen, -100000.0f);
                continue;
            }
            float dz = f.z - p.z;
            if (dz > JUMP_UP) continue;
            // Fast closed check before expensive clearance/drop checks
            int64_t fk = CellKey(f);
            auto fit = nodeByKey.find(fk);
            bool alreadyClosed = (fit != nodeByKey.end() && nodes[fit->second].closed);
            // (a refused drop into a gap still tries the leap across it: mp_coop_laser_crusher's 20u gap between the
            // crusher ledge and the soup lift plate - the drop into the soup had no room, and its `continue` skipped
            // the leap, so the plate was never reached)
            if (!alreadyClosed && !(!holes.empty() && InFloorHole(f)) && ClearBetween(p, f, dz > 0.0f ? dz + 4.0f : 0.0f)) {
                WpType type = dz > STEP_UP ? WP_JUMP : (dz < -STEP_UP ? WP_DROP : WP_WALK);
                if (type != WP_DROP || DropRoom(p, f)) {
                    float cost = stepLen * (type == WP_WALK ? walkScale : 1.0f) + (type == WP_JUMP ? 40.0f : 0.0f) +
                        (type == WP_DROP ? 8.0f + (-dz) * 0.05f : 0.0f);
                    PushNode(curIdx, f, cost, type, -1, ob);
                }
            }
            if (dz < -JUMP_UP) ExpandLeaps(curIdx, d, stepLen, f.z);
        }

        for (const auto& e : portals) {
            float reach = e.isFloor ? (PORTAL_HALF_H + CELL) : (CELL * 1.6f);
            if (FlatLen(e.entry - p) >= reach) continue;
            if (e.entryOnBridge) {
                if (fabsf(e.entry.z - p.z) > 8.0f || !WalkableW(p, e.entry, HALF)) continue;
            } else if (fabsf(e.entry.z - p.z) >= JUMP_UP) continue;
            PushNode(curIdx, e.exit, PORTAL_COST, e.isFlight ? WP_PORTAL_FLIGHT : WP_PORTAL, e.idx, false);
        }

        for (const auto& j : jumps) {
            if (Len(j.launch - p) > j.reach) continue;
            if (!ClearBetween(p, j.launch, 0.0f)) continue;
            PushNode(curIdx, j.land, j.cost, j.type, j.idx, false);
        }

        ExpandFunnels(curIdx);
        unsigned int gel = NodeGel(curIdx);
        if (gel & 1u) ExpandBounceGel(curIdx, gel);
        if (gel & 2u) ExpandPropulsion(curIdx);
        if (enableGel) ExpandLongjumps(curIdx, gel);
    }

    // ---- Post-processing: Centering, Reverse Smoothing, Portal Lanes ----

    void PostProcess(int endNodeIdx, bool reached, std::vector<OutWp>& out) {
        std::vector<int> chain;
        for (int idx = endNodeIdx; idx != -1; idx = nodes[idx].prev) chain.push_back(idx);
        std::reverse(chain.begin(), chain.end());

        std::vector<OutWp> path;
        path.reserve(chain.size() + 1);
        for (int idx : chain) {
            const PathNode& n = nodes[idx];
            OutWp w;
            w.type = n.type;
            w.pos = n.pos;
            w.refIdx = n.refIdx;
            w.speed = preferSpeed && n.type == WP_WALK && (NodeGel(idx) & 2u) != 0;
            if (n.type == WP_GEL) {
                w.gelTakeoff = n.gelTakeoff;
                w.gelDelay = n.gelDelay;
                w.gelFromBridge = n.gelFromBridge;
                w.gelRebound = n.gelRebound;
            }
            w.funnelGel = n.funnelGel;
            path.push_back(w);
        }
        if (reached) {
            OutWp g;
            g.type = WP_WALK;
            g.pos = goal;
            path.push_back(g);
        }

        // 1. Centering
        for (size_t i = 1; i + 1 < path.size(); ++i) {
            const OutWp& prev = path[i - 1];
            OutWp& cur = path[i];
            const OutWp& next = path[i + 1];
            if (cur.type != WP_WALK || next.type != WP_WALK || prev.refIdx != -1 || cur.speed) continue;
            Vec d = FlatNorm(next.pos - prev.pos);
            if (Len(d) < 0.5f) continue;
            Vec n = { -d.y, d.x, 0.0f };
            Vec base = cur.pos + Vec{ 0.0f, 0.0f, KNEE };
            TraceRes tl = Trace(base, base + n * CENTER_PROBE);
            TraceRes tr = Trace(base, base - n * CENTER_PROBE);
            float dl = tl.frac * CENTER_PROBE, dr = tr.frac * CENTER_PROBE, shift = 0.0f;
            if (tl.hit && tr.hit) shift = (dl - dr) * 0.5f;
            else if (tl.hit && dl < 48.0f) shift = -(48.0f - dl);
            else if (tr.hit && dr < 48.0f) shift = 48.0f - dr;
            if (shift > 48.0f) shift = 48.0f;
            if (shift < -48.0f) shift = -48.0f;
            if (fabsf(shift) < 4.0f) continue;
            Vec c = cur.pos + n * shift;
            Vec f; bool ob = false;
            if (!FindFloor(c.x, c.y, cur.pos.z + STEP_UP, cur.pos.z - STEP_UP, f, ob, false)) continue;
            if (fabsf(f.z - cur.pos.z) > 12.0f || InHazard(f)) continue;
            if (!ClearBetween(prev.pos, f, 0.0f) || !ClearBetween(f, next.pos, 0.0f)) continue;
            cur.pos = f;
        }

        // 2. Reverse Smoothing (tests furthest k first -> O(1) checks on straight segments)
        out.clear();
        if (path.empty()) return;
        out.push_back(path[0]);
        size_t i = 0;
        while (i + 1 < path.size()) {
            size_t maxK = path.size() - 1 < i + (size_t)12 ? path.size() - 1 : i + (size_t)12;
            size_t lim = i;
            // a shortcut ends at the first waypoint on or off speed paint: it must not cut past the run along it
            while (lim < maxK && path[lim + 1].type == WP_WALK && (lim == i || path[lim].speed == path[i].speed)) ++lim;
            size_t j = i + 1;
            for (size_t k = lim; k >= i + 2; --k) {
                if (WalkableW(path[i].pos, path[k].pos, SMOOTH_HALF) &&
                    FloorBeside(path[i].pos, path[k].pos, SMOOTH_FLOOR_SIDE)) {
                    j = k;
                    break;
                }
            }
            out.push_back(path[j]);
            i = j;
        }

        // 3. Portal Lanes
        for (size_t idx = 1; idx < out.size(); ++idx) {
            OutWp& w = out[idx];
            if (w.type != WP_PORTAL || w.refIdx < 0 || out[idx - 1].type != WP_WALK) continue;
            const PortalEdge* pe = nullptr;
            for (const auto& p : portals) if (p.idx == w.refIdx) { pe = &p; break; }
            if (!pe || pe->isFloor || fabsf(pe->nf.z) >= 0.5f) continue;

            Vec n = FlatNorm(pe->nf);
            Vec side = { -n.y, n.x, 0.0f };
            Vec fromP = out[idx - 1].pos;
            Vec rel = Flat(fromP - pe->po);
            float d = Dot(rel, n), curS = Dot(rel, side);
            if (d < 20.0f || d > 160.0f) continue;
            float clamped = curS > PORTAL_LANE_MAX ? PORTAL_LANE_MAX : (curS < -PORTAL_LANE_MAX ? -PORTAL_LANE_MAX : curS);

            float cands[16];
            int cCount = 0;
            for (float s = -PORTAL_LANE_MAX; s <= PORTAL_LANE_MAX + 0.1f && cCount < 16; s += 2.0f) cands[cCount++] = s;
            std::sort(cands, cands + cCount, [clamped](float a, float b) {
                float ka = fabsf(a - clamped) * 0.5f + fabsf(a);
                float kb = fabsf(b - clamped) * 0.5f + fabsf(b);
                return ka < kb;
            });

            bool gotLane = false;
            float bestS = 0.0f, off = 0.0f;
            Vec lanePos;
            for (int ci = 0; ci < cCount; ++ci) {
                float s = cands[ci];
                Vec lp = pe->po + n * d + side * s;
                Vec f; bool ob = false;
                if (!FindFloor(lp.x, lp.y, fromP.z + STEP_UP + 2.0f, fromP.z - STEP_UP - 2.0f, f, ob, false)) continue;
                if (InHazard(f)) continue;
                Vec mouth = pe->po + n * 4.0f + side * s;
                if (!ClearBetween(f, { mouth.x, mouth.y, f.z }, 0.0f)) continue;
                bestS = s;
                lanePos = f;
                off = fabsf(s - curS);
                gotLane = true;
                break;
            }
            if (!gotLane) continue;
            w.hasLane = true;
            w.lane = bestS;
            if (off < 3.0f) continue;
            if (idx >= 2 && out[idx - 2].refIdx == -1 && out[idx - 2].type == WP_WALK &&
                WalkableW(out[idx - 2].pos, lanePos, HALF)) {
                out[idx - 1].pos = lanePos;
                out[idx - 1].arrive = 6.0f;
            } else if (WalkableW(out[idx - 1].pos, lanePos, HALF)) {
                OutWp lw;
                lw.type = WP_WALK;
                lw.pos = lanePos;
                lw.arrive = 6.0f;
                out.insert(out.begin() + idx, lw);
                ++idx;
            }
        }
    }

    void SendResult(bool reached, int endNodeIdx) {
        std::vector<OutWp> out;
        PostProcess(endNodeIdx, reached, out);

        char line[512];
        _snprintf_s(line, sizeof(line), _TRUNCATE,
            "script if (\"SoloPathNativeBegin\" in getroottable()) SoloPathNativeBegin(%d, %d, %d, %.1f)\n",
            id, reached ? 1 : 0, expanded, elapsedMs);
        ServerCommand(line);

        std::string batch;
        batch.reserve(460);
        auto flushBatch = [&]() {
            if (batch.empty()) return;
            std::string cmd = "script if (\"SoloPathNativeWps\" in getroottable()) SoloPathNativeWps(" +
                std::to_string(id) + ", [" + batch + "])\n";
            ServerCommand(cmd.c_str());
            batch.clear();
        };

        for (const auto& w : out) {
            char item[200];
            if (w.type == WP_GEL) {
                _snprintf_s(item, sizeof(item), _TRUNCATE,
                    "[%d,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.3f,%d,%d]",
                    (int)w.type, w.pos.x, w.pos.y, w.pos.z,
                    w.gelTakeoff.x, w.gelTakeoff.y, w.gelTakeoff.z, w.gelDelay, w.gelFromBridge ? 1 : 0, w.gelRebound ? 1 : 0);
            } else if (w.type == WP_PORTAL || w.type == WP_PORTAL_FLIGHT) {
                if (w.hasLane) {
                    _snprintf_s(item, sizeof(item), _TRUNCATE,
                        "[%d,%.1f,%.1f,%.1f,%d,1,%.1f]",
                        (int)w.type, w.pos.x, w.pos.y, w.pos.z, w.refIdx, w.lane);
                } else {
                    _snprintf_s(item, sizeof(item), _TRUNCATE,
                        "[%d,%.1f,%.1f,%.1f,%d,0,0]",
                        (int)w.type, w.pos.x, w.pos.y, w.pos.z, w.refIdx);
                }
            } else if (w.type == WP_PROPULSION && w.refIdx >= 0 && w.refIdx < (int)propRuns.size()) {
                const PropRun& r = propRuns[w.refIdx];
                _snprintf_s(item, sizeof(item), _TRUNCATE,
                    "[%d,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.4f,%.4f,%.1f,%.1f,%.1f,%.1f,%.4f,%.1f,%u]",
                    (int)w.type, w.pos.x, w.pos.y, w.pos.z, r.takeoff.x, r.takeoff.y, r.takeoff.z, r.dir.x, r.dir.y,
                    r.lip.x, r.lip.y, r.lip.z, r.length, r.slope, r.horizontal, r.paint);
            } else if (w.type == WP_LONGJUMP && w.refIdx >= 0 && w.refIdx < (int)longJumps.size()) {
                const LongJump& j = longJumps[w.refIdx];
                _snprintf_s(item, sizeof(item), _TRUNCATE,
                    "[%d,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.4f,%.4f,%.1f,%.1f,%.1f,%.1f,%.1f,%.3f,%d,%u,%u]",
                    (int)w.type, w.pos.x, w.pos.y, w.pos.z, j.start.x, j.start.y, j.start.z, j.dir.x, j.dir.y,
                    j.blue.x, j.blue.y, j.blue.z, j.orange, j.h, j.flight, j.cells, j.gapLo, j.gapHi);
            } else if (w.type == WP_FUNNEL || w.type == WP_WALLJUMP) {
                _snprintf_s(item, sizeof(item), _TRUNCATE,
                    "[%d,%.1f,%.1f,%.1f,%d,%d]",
                    (int)w.type, w.pos.x, w.pos.y, w.pos.z, w.refIdx, w.funnelGel ? 1 : 0);
            } else {
                if (w.arrive > 0.0f) {
                    _snprintf_s(item, sizeof(item), _TRUNCATE,
                        "[%d,%.1f,%.1f,%.1f,%.1f]",
                        (int)w.type, w.pos.x, w.pos.y, w.pos.z, w.arrive);
                } else {
                    _snprintf_s(item, sizeof(item), _TRUNCATE,
                        "[%d,%.1f,%.1f,%.1f]",
                        (int)w.type, w.pos.x, w.pos.y, w.pos.z);
                }
            }
            if (!batch.empty() && batch.size() + strlen(item) + 1 > 380) flushBatch();
            if (!batch.empty()) batch.push_back(',');
            batch += item;
        }
        flushBatch();

        _snprintf_s(line, sizeof(line), _TRUNCATE,
            "script if (\"SoloPathNativeEnd\" in getroottable()) SoloPathNativeEnd(%d)\n", id);
        ServerCommand(line);
        running = false;
        FreePaintPowersSafe(&paintPowers);
    }

    // The search only looks ahead along the straight line, so speed paint off to the side was never found. Survey the
    // floor around start and goal once (the top floor of each column between their heights), group the speed painted
    // samples into patches, and let Estimate head for each patch.
    void SurveySpeedPaint() {
        speedHints.clear();
        speedBlobs.clear();
        if (!preferSpeed || !paintWorld) return;
        float x0 = (from.x < goal.x ? from.x : goal.x) - SPEED_SCAN_MARGIN, x1 = (from.x > goal.x ? from.x : goal.x) + SPEED_SCAN_MARGIN;
        float y0 = (from.y < goal.y ? from.y : goal.y) - SPEED_SCAN_MARGIN, y1 = (from.y > goal.y ? from.y : goal.y) + SPEED_SCAN_MARGIN;
        float zTop = (from.z > goal.z ? from.z : goal.z) + JUMP_UP + 20.0f;
        float zBot = (from.z < goal.z ? from.z : goal.z) - 160.0f;
        float step = SPEED_SCAN_STEP;
        while (((x1 - x0) / step + 1.0f) * ((y1 - y0) / step + 1.0f) > (float)SPEED_SCAN_MAX) step *= 1.25f;
        const int nx = (int)((x1 - x0) / step) + 1, ny = (int)((y1 - y0) / step) + 1;
        struct Sample { int ix, iy; Vec pos; int parent; };
        std::vector<Sample> found;
        std::unordered_map<int64_t, int> byCell;
        for (int ix = 0; ix < nx; ++ix) {
            for (int iy = 0; iy < ny; ++iy) {
                Vec f; bool ob = false;
                if (!FindFloor(x0 + ix * step, y0 + iy * step, zTop, zBot, f, ob, false)) continue;
                if (InHazard(f) || (ProbeFloorGelSafe(paintWorld, f, ob, &paintPowers) & 2u) == 0) continue;
                byCell[(int64_t)ix << 32 | (uint32_t)iy] = (int)found.size();
                found.push_back({ ix, iy, f, (int)found.size() });
            }
        }
        auto root = [&found](int i) {
            while (found[i].parent != i) {
                const int up = found[found[i].parent].parent;
                found[i].parent = up;
                i = up;
            }
            return i;
        };
        for (int i = 0; i < (int)found.size(); ++i) {
            for (int dx = 0; dx <= 1; ++dx) {
                for (int dy = -1; dy <= 1; ++dy) {
                    if (dx == 0 && dy <= 0) continue;
                    auto it = byCell.find((int64_t)(found[i].ix + dx) << 32 | (uint32_t)(found[i].iy + dy));
                    if (it == byCell.end() || fabsf(found[it->second].pos.z - found[i].pos.z) > STEP_UP) continue;
                    int a = root(i), b = root(it->second);
                    if (a != b) found[b].parent = a;
                }
            }
        }
        std::unordered_map<int, std::vector<int>> groups;
        for (int i = 0; i < (int)found.size(); ++i) groups[root(i)].push_back(i);
        int kept = 0;
        for (auto& g : groups) {
            if ((int)g.second.size() < SPEED_BLOB_MIN || (int)speedHints.size() >= SPEED_HINTS_MAX) continue;
            SpeedBlob b;
            b.first = (int)speedHints.size();
            float bestRest = 1e30f;
            for (int i : g.second) {
                float r = Len(goal - found[i].pos);
                if (r < bestRest) { bestRest = r; b.exit = found[i].pos; }
            }
            b.rest = bestRest;
            int room = SPEED_HINTS_MAX - b.first;
            int want = (int)g.second.size() < SPEED_BLOB_HINTS ? (int)g.second.size() : SPEED_BLOB_HINTS;
            if (want > room) want = room;
            for (int k = 0; k < want; ++k) speedHints.push_back(found[g.second[(size_t)k * g.second.size() / want]].pos);
            b.count = (int)speedHints.size() - b.first;
            speedBlobs.push_back(b);
            kept += (int)g.second.size();
        }
        char line[160];
        _snprintf_s(line, sizeof(line), _TRUNCATE, "path: speed paint survey %dx%d (step %.0f): %d painted, %d in %d patches",
            nx, ny, step, (int)found.size(), kept, (int)speedBlobs.size());
        Log(line);
    }

    void StartSearch() {
        filter.skipPtrs = skipPtrs.empty() ? nullptr : skipPtrs.data();
        filter.skipCount = (int)skipPtrs.size();
        if (enableGel) paintWorld = GetPaintWorldSafe();
        ComputePortalCosts();

        nodes.clear();
        nodes.reserve(1024);
        open.clear();
        open.reserve(1024);
        nodeByKey.clear();
        nodeByKey.reserve(1024);
        floorCache.clear();
        floorCache.reserve(1024);
        wallCostCache.clear();
        wallCostCache.reserve(1024);
        gelCache.clear();
        paintCache.clear();
        propRuns.clear();
        longJumps.clear();
        SurveySpeedPaint();

        // Check if start pos is on a light bridge (for bounce gel)
        bool startBridge = false;
        if (enableGel) {
            Vec dummy;
            FindFloor(from.x, from.y, from.z + 6.0f, from.z - 6.0f, dummy, startBridge, false);
        }

        PathNode start;
        start.key = CellKey(from);
        start.pos = from;
        start.g = 0.0f;
        start.f = HEURISTIC_W * Estimate(from);
        start.prev = -1;
        start.type = WP_WALK;
        start.onBridge = startBridge;
        nodes.push_back(start);
        nodeByKey[start.key] = 0;
        HeapPush(start.f, 0);

        expanded = 0;
        nearestIdx = 0;
        nearestDist = Len(goal - from);
        elapsedMs = 0.0;
        running = true;
        building = false;
    }

    void StepSlice() {
        if (!running) return;
        LARGE_INTEGER t0, now;
        QueryPerformanceCounter(&t0);
        if (g_qpf.QuadPart == 0) QueryPerformanceFrequency(&g_qpf);
        const double invFreqMs = 1000.0 / (double)g_qpf.QuadPart;

        int iter = 0;
        while (running) {
            if ((++iter & 15) == 0) {
                QueryPerformanceCounter(&now);
                double dt = (double)(now.QuadPart - t0.QuadPart) * invFreqMs;
                if (dt >= SLICE_MS) {
                    elapsedMs += dt;
                    return;
                }
            }
            if (open.empty() || expanded >= maxNodes) {
                QueryPerformanceCounter(&now);
                elapsedMs += (double)(now.QuadPart - t0.QuadPart) * invFreqMs;
                SendResult(false, nearestIdx);
                return;
            }
            int curIdx = HeapPop();
            if (nodes[curIdx].closed) continue;
            nodes[curIdx].closed = true;
            ++expanded;

            Vec curPos = nodes[curIdx].pos;
            float hd = Len(goal - curPos);
            if (!keepStartOnPartial && hd < nearestDist) {
                nearestDist = hd;
                nearestIdx = curIdx;
            }
            if (nodes[curIdx].fallVz <= 0.0f && FlatLen(goal - curPos) < CELL * 1.5f && fabsf(goal.z - curPos.z) < JUMP_UP &&
                ClearBetween(curPos, goal, goal.z - curPos.z)) {
                QueryPerformanceCounter(&now);
                elapsedMs += (double)(now.QuadPart - t0.QuadPart) * invFreqMs;
                SendResult(true, curIdx);
                return;
            }
            ExpandNode(curIdx);
        }
    }
};

static SearchState g_path;

static void PathFrame() {
    if (g_path.running) g_path.StepSlice();
}

// a funnel chain index from the script (fseg / fexit / fxfer): a map has a handful; anything past this is not one
static const int kMaxFunnelChains = 256;

static bool HandlePathCommand(const CCommand& args) {
    const char* cmd = args.argv[0];
    if (_strnicmp(cmd, "solo_path_", 10) != 0) return false;
    const char* sub = cmd + 10;

    if (_stricmp(sub, "dbg") == 0 && args.argc >= 4) {
        g_path.dbgAt = { (float)atof(args.argv[1]), (float)atof(args.argv[2]), 0.0f };
        g_path.dbgR = (float)atof(args.argv[3]);
        return true;
    }
    if (_stricmp(sub, "begin") == 0 && args.argc >= 10) {
        g_path.Reset();
        g_path.dbgLeft = 200;
        g_path.id = atoi(args.argv[1]);
        g_path.from = { (float)atof(args.argv[2]), (float)atof(args.argv[3]), (float)atof(args.argv[4]) };
        g_path.goal = { (float)atof(args.argv[5]), (float)atof(args.argv[6]), (float)atof(args.argv[7]) };
        g_path.maxNodes = atoi(args.argv[8]);
        if (g_path.maxNodes < 100) g_path.maxNodes = 100;
        if (g_path.maxNodes > 10000) g_path.maxNodes = 10000;
        int flags = atoi(args.argv[9]);
        g_path.enableGel = (flags & 1) != 0;
        g_path.preferSpeed = g_path.enableGel && (flags & 8) != 0;
        g_path.nativeJump = (flags & 2) != 0;
        g_path.keepStartOnPartial = (flags & 4) != 0;
        g_path.building = true;
        return true;
    }
    if (_stricmp(sub, "cancel") == 0) {
        if (args.argc < 2 || atoi(args.argv[1]) == g_path.id) g_path.Reset();
        return true;
    }
    if (!g_path.building) return true;

    if (_stricmp(sub, "guide") == 0 && args.argc >= 5) {
        g_path.hasGuide = true;
        g_path.guidePos = { (float)atof(args.argv[1]), (float)atof(args.argv[2]), (float)atof(args.argv[3]) };
        g_path.guideCost = (float)atof(args.argv[4]);
        return true;
    }
    if (_stricmp(sub, "skip") == 0) {
        if (g_edictBase) {
            for (int i = 1; i < args.argc; ++i) {
                int idx = atoi(args.argv[i]);
                if (idx > 0 && idx < 2048) {
                    void* ent = EdictEnt(g_edictBase + idx * g_edictSize);
                    if (ent && HandleIs(ent, idx)) g_path.skipPtrs.push_back(ent);
                }
            }
        }
        return true;
    }
    if (_stricmp(sub, "box") == 0 && args.argc >= 8) {
        int kind = atoi(args.argv[1]);
        Aabb b;
        b.mins = { (float)atof(args.argv[2]), (float)atof(args.argv[3]), (float)atof(args.argv[4]) };
        b.maxs = { (float)atof(args.argv[5]), (float)atof(args.argv[6]), (float)atof(args.argv[7]) };
        if (kind == 0) g_path.hazards.push_back(b);
        else if (kind == 1) g_path.plates.push_back(b);
        else if (kind == 2) {
            ObstacleObb ob;
            ob.o = { 0, 0, 0 };
            ob.f = { 1, 0, 0 };
            ob.l = { 0, 1, 0 };
            ob.u = { 0, 0, 1 };
            ob.mins = ob.lo = b.mins;
            ob.maxs = ob.hi = b.maxs;
            g_path.obstacles.push_back(ob);
        }
        return true;
    }
    if (_stricmp(sub, "blocked") == 0 && args.argc >= 6) {
        BlockedSpot bs;
        bs.pos = { (float)atof(args.argv[1]), (float)atof(args.argv[2]), (float)atof(args.argv[3]) };
        bs.r = (float)atof(args.argv[4]);
        bs.column = atoi(args.argv[5]) != 0;
        g_path.blocked.push_back(bs);
        return true;
    }
    if (_stricmp(sub, "hole") == 0 && args.argc >= 10) {
        FloorHole h;
        h.o = { (float)atof(args.argv[1]), (float)atof(args.argv[2]), (float)atof(args.argv[3]) };
        h.l = { (float)atof(args.argv[4]), (float)atof(args.argv[5]), (float)atof(args.argv[6]) };
        h.u = { (float)atof(args.argv[7]), (float)atof(args.argv[8]), (float)atof(args.argv[9]) };
        g_path.holes.push_back(h);
        return true;
    }
    if (_stricmp(sub, "obst") == 0 && args.argc >= 19) {
        ObstacleObb b;
        b.o    = { (float)atof(args.argv[1]),  (float)atof(args.argv[2]),  (float)atof(args.argv[3]) };
        b.f    = { (float)atof(args.argv[4]),  (float)atof(args.argv[5]),  (float)atof(args.argv[6]) };
        b.l    = { (float)atof(args.argv[7]),  (float)atof(args.argv[8]),  (float)atof(args.argv[9]) };
        b.u    = { (float)atof(args.argv[10]), (float)atof(args.argv[11]), (float)atof(args.argv[12]) };
        b.mins = { (float)atof(args.argv[13]), (float)atof(args.argv[14]), (float)atof(args.argv[15]) };
        b.maxs = { (float)atof(args.argv[16]), (float)atof(args.argv[17]), (float)atof(args.argv[18]) };
        Vec lo = { 1e9f, 1e9f, 1e9f }, hi = { -1e9f, -1e9f, -1e9f };
        const float xs[2] = { b.mins.x, b.maxs.x };
        const float ys[2] = { b.mins.y, b.maxs.y };
        const float zs[2] = { b.mins.z, b.maxs.z };
        for (float cx : xs) for (float cy : ys) for (float cz : zs) {
            Vec p = b.o + b.f * cx + b.l * cy + b.u * cz;
            if (p.x < lo.x) lo.x = p.x; if (p.y < lo.y) lo.y = p.y; if (p.z < lo.z) lo.z = p.z;
            if (p.x > hi.x) hi.x = p.x; if (p.y > hi.y) hi.y = p.y; if (p.z > hi.z) hi.z = p.z;
        }
        b.lo = lo; b.hi = hi;
        g_path.obstacles.push_back(b);
        return true;
    }
    if (_stricmp(sub, "mface") == 0 && args.argc >= 10) {
        // solo_path_mface nx ny nz x0 y0 z0 x1 y1 z1 ...
        MapFace fc;
        fc.n = { (float)atof(args.argv[1]), (float)atof(args.argv[2]), (float)atof(args.argv[3]) };
        fc.minx = fc.miny = fc.zmin = 1e9f;
        fc.maxx = fc.maxy = fc.zmax = -1e9f;
        for (int i = 4; i + 2 < args.argc; i += 3) {
            Vec p = { (float)atof(args.argv[i]), (float)atof(args.argv[i + 1]), (float)atof(args.argv[i + 2]) };
            fc.pts.push_back(p);
            if (p.x < fc.minx) fc.minx = p.x; if (p.x > fc.maxx) fc.maxx = p.x;
            if (p.y < fc.miny) fc.miny = p.y; if (p.y > fc.maxy) fc.maxy = p.y;
            if (p.z < fc.zmin) fc.zmin = p.z; if (p.z > fc.zmax) fc.zmax = p.z;
        }
        if (!fc.pts.empty()) {
            fc.c = fc.pts[0];
            g_path.mapFaces.push_back(std::move(fc));
        }
        return true;
    }
    if (_stricmp(sub, "portal") == 0 && args.argc >= 17) {
        PortalEdge pe;
        pe.idx = atoi(args.argv[1]);
        pe.entry = { (float)atof(args.argv[2]), (float)atof(args.argv[3]), (float)atof(args.argv[4]) };
        pe.exit  = { (float)atof(args.argv[5]), (float)atof(args.argv[6]), (float)atof(args.argv[7]) };
        pe.isFloor = atoi(args.argv[8]) != 0;
        pe.entryOnBridge = atoi(args.argv[9]) != 0;
        pe.isFlight = atoi(args.argv[10]) != 0;
        pe.po = { (float)atof(args.argv[11]), (float)atof(args.argv[12]), (float)atof(args.argv[13]) };
        pe.nf = { (float)atof(args.argv[14]), (float)atof(args.argv[15]), (float)atof(args.argv[16]) };
        g_path.portals.push_back(pe);
        return true;
    }
    if (_stricmp(sub, "jump") == 0 && args.argc >= 11) {
        JumpEdge je;
        je.idx = atoi(args.argv[1]);
        je.type = (WpType)atoi(args.argv[2]);
        je.launch = { (float)atof(args.argv[3]), (float)atof(args.argv[4]), (float)atof(args.argv[5]) };
        je.land   = { (float)atof(args.argv[6]), (float)atof(args.argv[7]), (float)atof(args.argv[8]) };
        je.cost = (float)atof(args.argv[9]);
        je.reach = (float)atof(args.argv[10]);
        g_path.jumps.push_back(je);
        return true;
    }
    if (_stricmp(sub, "fseg") == 0 && args.argc >= 10) {
        int ci = atoi(args.argv[1]);
        FunnelSeg sg;
        sg.entIdx = atoi(args.argv[2]);
        sg.s = { (float)atof(args.argv[3]), (float)atof(args.argv[4]), (float)atof(args.argv[5]) };
        sg.f = { (float)atof(args.argv[6]), (float)atof(args.argv[7]), (float)atof(args.argv[8]) };
        sg.len = (float)atof(args.argv[9]);
        if (ci >= 0 && ci < kMaxFunnelChains) {
            if ((size_t)ci >= g_path.funnels.size()) g_path.funnels.resize((size_t)ci + 1);
            g_path.funnels[(size_t)ci].segs.push_back(sg);
        }
        g_path.allFsegs.push_back(sg);
        return true;
    }
    if (_stricmp(sub, "fexit") == 0 && args.argc >= 8) {
        int ci = atoi(args.argv[1]);
        if (ci >= 0 && ci < kMaxFunnelChains) {
            if ((size_t)ci >= g_path.funnels.size()) g_path.funnels.resize((size_t)ci + 1);
            FunnelExit x;
            x.edgeIdx = atoi(args.argv[2]);
            x.along = (float)atof(args.argv[3]);
            x.F = { (float)atof(args.argv[4]), (float)atof(args.argv[5]), (float)atof(args.argv[6]) };
            x.qz = (float)atof(args.argv[7]);
            g_path.funnels[(size_t)ci].exits.push_back(x);
        }
        return true;
    }
    if (_stricmp(sub, "fxfer") == 0 && args.argc >= 11) {
        int ci = atoi(args.argv[1]);
        if (ci >= 0 && ci < kMaxFunnelChains) {
            if ((size_t)ci >= g_path.funnels.size()) g_path.funnels.resize((size_t)ci + 1);
            FunnelXfer xf;
            xf.edgeIdx = atoi(args.argv[2]);
            xf.fromAlong = (float)atof(args.argv[3]);
            xf.toAlong = (float)atof(args.argv[4]);
            xf.d = (float)atof(args.argv[5]);
            xf.exitAlong = (float)atof(args.argv[6]);
            xf.F = { (float)atof(args.argv[7]), (float)atof(args.argv[8]), (float)atof(args.argv[9]) };
            xf.qz = (float)atof(args.argv[10]);
            g_path.funnels[(size_t)ci].xfers.push_back(xf);
        }
        return true;
    }
    if (_stricmp(sub, "infunnel") == 0 && args.argc >= 3) {
        g_path.hasInFunnel = true;
        g_path.inFunnelChain = atoi(args.argv[1]);
        g_path.inFunnelAlong = (float)atof(args.argv[2]);
        return true;
    }
    if (_stricmp(sub, "run") == 0 && args.argc >= 2) {
        if (atoi(args.argv[1]) == g_path.id) {
            g_path.StartSearch();
            g_path.StepSlice();
        }
        return true;
    }
    return true;
}

} // namespace solo_path
