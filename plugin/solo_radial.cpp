// solo_radial: minimal Portal 2 server plugin.
// Forwards the co-op radial/ping client commands (CoopPingTool, signify) to the solo VScript mod as
//   script SoloOnRadial(<client index>, "<raw command>")
// and lets the game handle the command normally (PLUGIN_CONTINUE), so the native ping still shows.
//
// ABI notes (verified against this build, see tools/pe_vtable.py):
//  - IServerPluginCallbacks "ISERVERPLUGINCALLBACKS003": Source 2013 order + ClientFullyConnect after
//    ClientActive (21 slots; ClientCommand = slot 16) - from Valve's own serverplugin_empty.dll.
//  - IVEngineServer "VEngineServer022": ServerCommand = vtable slot 37 (references
//    "ServerCommand with NULL string").
//  - CCommand layout: argc, argv0size, argS[512], argv buffer[512], argv[64].
//  - IVGui "VGUI_ivgui008" (vgui2.dll): PostMessage(VPANEL target, KeyValues*, VPANEL from, float delay) = slot 23
//    (IAppSystem 0-7, Start 8 ... ShutdownMessage 12 ("ShutdownRequest"), MarkPanelForDeletion 20 ("Delete"),
//    PostMessage 23 = the only slot with 4 stack args there).
//  - KeyValues (Alien Swarm / Portal 2 tier1): +4 char* m_sValue, +16 char m_iDataType (1 = string), +24 m_pSub.
//
// Main menu: the plugin is loaded at startup (addons/solo_radial.vdf). The co-op mode dialog (coopmode.res override)
// has a "Solo play" button whose command "SoloCoopStart" the game's menu code ignores; we see it go by in
// IVGui::PostMessage and start solo co-op (exec solo + ss_map the hub).

#include <windows.h>
#include <stdio.h>
#include <string.h>

typedef void* (*CreateInterfaceFn)(const char* name, int* ret);
typedef void (*MsgFn)(const char* fmt, ...);

struct CCommand {
    int argc;
    int argv0size;
    char argSBuffer[512];
    char argvBuffer[512];
    const char* argv[64];
};

enum PLUGIN_RESULT { PLUGIN_CONTINUE = 0, PLUGIN_OVERRIDE, PLUGIN_STOP };

static MsgFn g_Msg = nullptr;
static void* g_engine = nullptr;     // IVEngineServer*
static int g_cmdClient = -1;

static void Log(const char* s) { if (g_Msg) g_Msg("[SOLO-PLUGIN] %s\n", s); }

// IVEngineServer::ServerCommand(const char*) - thiscall via vtable slot 37
static void ServerCommand(const char* cmd) {
    if (!g_engine) return;
    typedef void(__thiscall * Fn)(void* self, const char* str);
    Fn fn = (*reinterpret_cast<Fn**>(g_engine))[37];
    fn(g_engine, cmd);
}

static void ProgressPath(char* out, size_t size);

// ---- main menu "Solo play" button ----
typedef void(__thiscall* PostMessageFn)(void* self, unsigned int target, void* kv, unsigned int from, float delay);
static PostMessageFn g_origPostMessage = nullptr;
static void* g_vgui = nullptr;
static DWORD g_soloStartTick = 0;

static bool IsSoloStartMessage(void* kv) {
    __try {
        if (!kv) return false;
        void* sub = *reinterpret_cast<void**>(reinterpret_cast<char*>(kv) + 24);
        if (!sub) return false;
        if (*(reinterpret_cast<char*>(sub) + 16) != 1) return false;   // TYPE_STRING
        const char* v = *reinterpret_cast<const char**>(reinterpret_cast<char*>(sub) + 4);
        return v && strcmp(v, "SoloCoopStart") == 0;
    } __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
}

static void __fastcall HookPostMessage(void* self, void* /*edx*/, unsigned int target, void* kv, unsigned int from, float delay) {
    if (IsSoloStartMessage(kv) && GetTickCount() - g_soloStartTick > 3000) {
        g_soloStartTick = GetTickCount();
        // no progress file yet: calibration first (like a new co-op player). The script creates the file on the
        // first hub visit (progress.nut, SoloProgressLoaded).
        char path[MAX_PATH + 64];
        ProgressPath(path, sizeof(path));
        bool fresh = GetFileAttributesA(path) == INVALID_FILE_ATTRIBUTES;
        Log(fresh ? "menu: solo co-op start (no progress yet -> calibration)" : "menu: solo co-op start (hub)");
        ServerCommand("exec solo\n");
        ServerCommand(fresh ? "ss_map mp_coop_start\n" : "ss_map mp_coop_lobby_3\n");
    }
    g_origPostMessage(self, target, kv, from, delay);
}

static void HookMenu() {
    if (g_origPostMessage) return;
    HMODULE vg = GetModuleHandleA("vgui2.dll");
    CreateInterfaceFn ci = vg ? (CreateInterfaceFn)GetProcAddress(vg, "CreateInterface") : nullptr;
    g_vgui = ci ? ci("VGUI_ivgui008", nullptr) : nullptr;
    if (!g_vgui) { Log("menu hook: VGUI_ivgui008 missing"); return; }
    void** vt = *reinterpret_cast<void***>(g_vgui);
    DWORD old;
    if (!VirtualProtect(&vt[23], sizeof(void*), PAGE_EXECUTE_READWRITE, &old)) { Log("menu hook: VirtualProtect failed"); return; }
    g_origPostMessage = reinterpret_cast<PostMessageFn>(vt[23]);
    vt[23] = reinterpret_cast<void*>(&HookPostMessage);
    VirtualProtect(&vt[23], sizeof(void*), old, &old);
    Log("menu hook installed");
}

static void UnhookMenu() {
    if (!g_origPostMessage || !g_vgui) return;
    void** vt = *reinterpret_cast<void***>(g_vgui);
    DWORD old;
    if (VirtualProtect(&vt[23], sizeof(void*), PAGE_EXECUTE_READWRITE, &old)) {
        vt[23] = reinterpret_cast<void*>(g_origPostMessage);
        VirtualProtect(&vt[23], sizeof(void*), old, &old);
    }
    g_origPostMessage = nullptr;
}

// ---- co-op progress store (splitscreen reports every level as complete, so the mod keeps its own) ----
// One line of space-separated per-course level bitmasks, e.g. "63 0 0 0 0 0", in
// <Portal 2>\portal2\SAVE\solo_coop_progress.txt. The script sends (as client commands, via cmd1):
//   solo_progress_get          -> plugin answers with: script SoloProgressLoaded("<line>")
//   solo_progress_set <n> ...  -> plugin stores the numbers
static void ProgressPath(char* out, size_t size) {
    char dll[MAX_PATH] = {0};
    HMODULE self = nullptr;
    GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
        reinterpret_cast<LPCSTR>(&ProgressPath), &self);
    GetModuleFileNameA(self, dll, MAX_PATH);
    // ...\Portal 2\update\addons\solo_radial.dll -> ...\Portal 2
    for (int up = 0; up < 3; up++) { char* s = strrchr(dll, '\\'); if (s) *s = 0; }
    _snprintf_s(out, size, _TRUNCATE, "%s\\portal2\\SAVE\\solo_coop_progress.txt", dll);
}

// keep digits and single spaces only
static void SanitizeNumbers(const char* in, char* out, size_t size) {
    size_t n = 0;
    for (const char* p = in; p && *p && n < size - 1; p++) {
        if (*p >= '0' && *p <= '9') out[n++] = *p;
        else if (n > 0 && out[n - 1] != ' ') out[n++] = ' ';
    }
    while (n > 0 && out[n - 1] == ' ') n--;
    out[n] = 0;
}

static void ProgressGet() {
    char path[MAX_PATH + 64], buf[256] = {0}, clean[256], line[400];
    ProgressPath(path, sizeof(path));
    FILE* f = nullptr;
    if (fopen_s(&f, path, "rb") == 0 && f) { fread(buf, 1, sizeof(buf) - 1, f); fclose(f); }
    SanitizeNumbers(buf, clean, sizeof(clean));
    _snprintf_s(line, sizeof(line), _TRUNCATE, "script SoloProgressLoaded(\"%s\")\n", clean);
    ServerCommand(line);
}

static void ProgressSet(const CCommand& args) {
    char joined[256] = {0}, clean[256], path[MAX_PATH + 64];
    size_t n = 0;
    for (int i = 1; i < args.argc && n < sizeof(joined) - 2; i++) {
        for (const char* p = args.argv[i]; p && *p && n < sizeof(joined) - 2; p++) joined[n++] = *p;
        joined[n++] = ' ';
    }
    joined[n] = 0;
    SanitizeNumbers(joined, clean, sizeof(clean));
    ProgressPath(path, sizeof(path));
    FILE* f = nullptr;
    if (fopen_s(&f, path, "wb") == 0 && f) {
        fputs(clean, f); fclose(f);
        char msg[400]; _snprintf_s(msg, sizeof(msg), _TRUNCATE, "progress saved: %s", clean); Log(msg);
    } else Log("progress save FAILED");
}

// ---- frame timing (real wall clock between GameFrame calls), for measuring script stalls ----
//   solo_perf_begin -> reset;  solo_perf_end -> echo "[SOLO-PERF] frames N max X ms avg Y ms over>33ms Z"
static LARGE_INTEGER g_qpf, g_lastFrame;
static double g_perfMax = 0, g_perfSum = 0; static int g_perfN = 0, g_perfSlow = 0; static bool g_perfOn = false;
static void PerfFrame() {
    LARGE_INTEGER now; QueryPerformanceCounter(&now);
    if (g_qpf.QuadPart == 0) QueryPerformanceFrequency(&g_qpf);
    if (g_perfOn && g_lastFrame.QuadPart != 0) {
        double ms = (now.QuadPart - g_lastFrame.QuadPart) * 1000.0 / g_qpf.QuadPart;
        if (ms > g_perfMax) g_perfMax = ms;
        g_perfSum += ms; g_perfN++; if (ms > 33.4) g_perfSlow++;
    }
    g_lastFrame = now;
}

class SoloRadialPlugin {
public:
    // 0
    virtual bool Load(CreateInterfaceFn interfaceFactory, CreateInterfaceFn gameServerFactory) {
        if (m_loaded) return false;   // already loaded at startup (addons/solo_radial.vdf): a second plugin_load is refused
        HMODULE t0 = GetModuleHandleA("tier0.dll");
        if (t0) g_Msg = (MsgFn)GetProcAddress(t0, "Msg");
        g_engine = interfaceFactory ? interfaceFactory("VEngineServer022", nullptr) : nullptr;
        Log(g_engine ? "loaded (engine ok)" : "loaded but VEngineServer022 missing!");
        ServerCommand("echo [SOLO-PLUGIN] servercommand ok\n");
        if (g_engine) { HookMenu(); m_loaded = true; }
        return g_engine != nullptr;
    }
    virtual void Unload() { UnhookMenu(); m_loaded = false; Log("unloaded"); }                                    // 1
    virtual void Pause() {}                                                        // 2
    virtual void UnPause() {}                                                      // 3
    virtual const char* GetPluginDescription() { return "solo_radial (Portal 2 solo co-op)"; } // 4
    virtual void LevelInit(const char*) {}                                         // 5
    virtual void ServerActivate(void*, int, int) {}                                // 6
    virtual void GameFrame(bool) { PerfFrame(); }                                  // 7
    virtual void LevelShutdown() {}                                                // 8
    virtual void ClientActive(void*) {}                                            // 9
    virtual void ClientFullyConnect(void*) {}                                      // 10
    virtual void ClientDisconnect(void*) {}                                        // 11
    virtual void ClientPutInServer(void*, const char*) {}                          // 12
    virtual void SetCommandClient(int index) { g_cmdClient = index; }              // 13
    virtual void ClientSettingsChanged(void*) {}                                   // 14
    virtual PLUGIN_RESULT ClientConnect(bool*, void*, const char*, const char*, char*, int) { return PLUGIN_CONTINUE; } // 15
    virtual PLUGIN_RESULT ClientCommand(void* edict, const CCommand& args) {      // 16
        if (args.argc <= 0 || !args.argv[0]) return PLUGIN_CONTINUE;
        if (_stricmp(args.argv[0], "solo_progress_get") == 0) { ProgressGet(); return PLUGIN_STOP; }
        if (_stricmp(args.argv[0], "solo_perf_begin") == 0) { g_perfMax = g_perfSum = 0; g_perfN = g_perfSlow = 0; g_perfOn = true; return PLUGIN_STOP; }
        if (_stricmp(args.argv[0], "solo_perf_end") == 0) {
            char line[200];
            _snprintf_s(line, sizeof(line), _TRUNCATE, "echo [SOLO-PERF] frames %d max %.1f ms avg %.1f ms over33ms %d\n",
                g_perfN, g_perfMax, g_perfN ? g_perfSum / g_perfN : 0.0, g_perfSlow);
            g_perfOn = false; ServerCommand(line); return PLUGIN_STOP;
        }
        if (_stricmp(args.argv[0], "solo_progress_set") == 0) { ProgressSet(args); return PLUGIN_STOP; }
        // gestures ("taunt smallWave" ...): let the bot answer a wave. The game still handles the command.
        if (_stricmp(args.argv[0], "taunt") == 0 && args.argc >= 2 && args.argv[1]) {
            char name[64]; size_t n = 0;
            for (const char* p = args.argv[1]; *p && n < sizeof(name) - 1; p++)
                if ((*p >= 'a' && *p <= 'z') || (*p >= 'A' && *p <= 'Z') || (*p >= '0' && *p <= '9') || *p == '_') name[n++] = *p;
            name[n] = 0;
            char line[160];
            _snprintf_s(line, sizeof(line), _TRUNCATE, "script if (\"SoloOnTaunt\" in getroottable()) SoloOnTaunt(%d, \"%s\")\n", g_cmdClient, name);
            ServerCommand(line);
            return PLUGIN_CONTINUE;
        }
        // CoopPingTool(<?>,<surface: 2 portalable / 1 not>) is sent for every ping;
        // "signify <command> <int> <x y z> <...>" carries the radial menu choice (move_here, portal_place_floor, ...).
        if (_strnicmp(args.argv[0], "CoopPingTool", 12) != 0 && _stricmp(args.argv[0], "signify") != 0)
            return PLUGIN_CONTINUE;
        // raw text, sanitised for a Squirrel string literal
        char raw[256]; size_t n = 0;
        for (int i = 0; i < args.argc && n < sizeof(raw) - 2; i++) {
            for (const char* p = args.argv[i]; p && *p && n < sizeof(raw) - 2; p++)
                raw[n++] = (*p == '"' || *p == '\\' || *p == ';' || *p < 32) ? '_' : *p;
            if (i + 1 < args.argc) raw[n++] = ' ';
        }
        raw[n] = 0;
        char line[400];
        _snprintf_s(line, sizeof(line), _TRUNCATE, "client %d: %s", g_cmdClient, raw);
        Log(line);
        _snprintf_s(line, sizeof(line), _TRUNCATE, "script if (\"SoloOnRadial\" in getroottable()) SoloOnRadial(%d, \"%s\")\n", g_cmdClient, raw);
        ServerCommand(line);
        return PLUGIN_CONTINUE;
    }
    virtual PLUGIN_RESULT NetworkIDValidated(const char*, const char*) { return PLUGIN_CONTINUE; } // 17
    virtual void OnQueryCvarValueFinished(int, void*, int, const char*, const char*) {}          // 18
    virtual void OnEdictAllocated(void*) {}                                        // 19
    virtual void OnEdictFreed(const void*) {}                                      // 20
    bool m_loaded = false;   // (data member: not part of the vtable)
};

static SoloRadialPlugin g_plugin;

extern "C" __declspec(dllexport) void* CreateInterface(const char* name, int* ret) {
    if (name && strcmp(name, "ISERVERPLUGINCALLBACKS003") == 0) {
        if (ret) *ret = 0;
        return &g_plugin;
    }
    if (ret) *ret = 1;
    return nullptr;
}
