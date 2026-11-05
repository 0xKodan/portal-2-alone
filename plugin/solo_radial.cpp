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

class SoloRadialPlugin {
public:
    // 0
    virtual bool Load(CreateInterfaceFn interfaceFactory, CreateInterfaceFn gameServerFactory) {
        HMODULE t0 = GetModuleHandleA("tier0.dll");
        if (t0) g_Msg = (MsgFn)GetProcAddress(t0, "Msg");
        g_engine = interfaceFactory ? interfaceFactory("VEngineServer022", nullptr) : nullptr;
        Log(g_engine ? "loaded (engine ok)" : "loaded but VEngineServer022 missing!");
        ServerCommand("echo [SOLO-PLUGIN] servercommand ok\n");
        return g_engine != nullptr;
    }
    virtual void Unload() { Log("unloaded"); }                                    // 1
    virtual void Pause() {}                                                        // 2
    virtual void UnPause() {}                                                      // 3
    virtual const char* GetPluginDescription() { return "solo_radial (Portal 2 solo co-op)"; } // 4
    virtual void LevelInit(const char*) {}                                         // 5
    virtual void ServerActivate(void*, int, int) {}                                // 6
    virtual void GameFrame(bool) {}                                                // 7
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
        _snprintf_s(line, sizeof(line), _TRUNCATE, "script SoloOnRadial(%d, \"%s\")\n", g_cmdClient, raw);
        ServerCommand(line);
        return PLUGIN_CONTINUE;
    }
    virtual PLUGIN_RESULT NetworkIDValidated(const char*, const char*) { return PLUGIN_CONTINUE; } // 17
    virtual void OnQueryCvarValueFinished(int, void*, int, const char*, const char*) {}          // 18
    virtual void OnEdictAllocated(void*) {}                                        // 19
    virtual void OnEdictFreed(const void*) {}                                      // 20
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
