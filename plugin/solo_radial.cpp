// solo_radial: minimal Portal 2 server plugin.
// Forwards the co-op radial/ping client commands (CoopPingTool, signify) to the solo VScript mod as
//   script SoloOnRadial(<client index>, "<raw command>")
// and lets the game handle the command normally (PLUGIN_CONTINUE), so the native ping still shows (while stacking a wait
// shows its seconds only: PartnerPing; the bot's ping comes when the stacked action is done: solo_pingshow).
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
#include <shlobj.h>
#pragma comment(lib, "shell32.lib")
#include <imm.h>
#pragma comment(lib, "imm32.lib")
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <stddef.h>
#include <float.h>
#include <math.h>
#include <vector>
#include <string>
#include <algorithm>

// ---- file paths: UTF-8 inside the plugin, wide at the Windows calls ----
// The *A APIs and fopen go through the system code page, so a game folder (or user name) with letters outside it -
// a Japanese folder name on a Korean Windows - came back as '?' and every file the mod keeps failed. The paths are
// built from GetModuleFileNameW as UTF-8 and turned back into UTF-16 for each call.
static constexpr size_t kPathU8 = MAX_PATH * 3 + 96;   // a MAX_PATH path in UTF-8 (3 bytes a letter) with room for a name
static std::wstring PathW(const char* u8) {
    const int n = MultiByteToWideChar(CP_UTF8, 0, u8, -1, nullptr, 0);
    std::wstring w(n > 0 ? n - 1 : 0, L'\0');
    if (n > 1) MultiByteToWideChar(CP_UTF8, 0, u8, -1, &w[0], n);
    return w;
}
static void ModuleFileU8(HMODULE m, char* out, size_t size) {
    wchar_t w[MAX_PATH * 2] = {0};
    GetModuleFileNameW(m, w, MAX_PATH * 2);
    if (!WideCharToMultiByte(CP_UTF8, 0, w, -1, out, (int)size, nullptr, nullptr) && size) out[0] = 0;
}
static FILE* FileOpenU8(const char* path, const char* mode) {
    wchar_t wm[8] = {0};
    for (int i = 0; mode[i] && i < 7; i++) wm[i] = (wchar_t)mode[i];
    FILE* f = nullptr;
    return _wfopen_s(&f, PathW(path).c_str(), wm) == 0 ? f : nullptr;
}
static bool FileExistsU8(const char* path) { return GetFileAttributesW(PathW(path).c_str()) != INVALID_FILE_ATTRIBUTES; }
static bool FileMoveU8(const char* from, const char* to) {
    return MoveFileExW(PathW(from).c_str(), PathW(to).c_str(), MOVEFILE_REPLACE_EXISTING) != 0;
}
static bool FileDeleteU8(const char* path) { return DeleteFileW(PathW(path).c_str()) != 0; }
static bool DirMakeU8(const char* path) { return CreateDirectoryW(PathW(path).c_str(), nullptr) != 0; }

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

#include "solo_sigs.h"
#include "solo_floors.h"

// IVEngineServer::PrecacheModel(const char*, bool preload) - vtable slot 5 (references "CVEngineServer::PrecacheModel:
// '%s' overflow", tools/pe_vtable.py); returns the model index
static int PrecacheModel(const char* name) {
    if (!g_engine) return 0;
    typedef int(__thiscall * Fn)(void* self, const char* s, bool preload);
    Fn fn = (*reinterpret_cast<Fn**>(g_engine))[5];
    return fn(g_engine, name, true);
}

// IVEngineServer::ServerCommand(const char*) - thiscall via vtable slot 37
static void ServerCommand(const char* cmd) {
    if (!g_engine) return;
    typedef void(__thiscall * Fn)(void* self, const char* str);
    Fn fn = (*reinterpret_cast<Fn**>(g_engine))[37];
    fn(g_engine, cmd);
}

static void ProgressPath(char* out, size_t size);

// ---- main menu "Solo play" button, Options > "Play Solo" ----
typedef void(__thiscall* PostMessageFn)(void* self, unsigned int target, void* kv, unsigned int from, float delay);
static PostMessageFn g_origPostMessage = nullptr;
static void* g_vgui = nullptr;
static DWORD g_soloStartTick = 0;
// Play Solo's game (SoloActivate): the Play Solo button (or a launch with "+exec solo", tools/launch.ps1) marks the next
// map load as its start; that load (LevelInit) makes it this run's solo session, which carries over the co-op map
// changes and ends at the next new game (LevelInit with the local client not connected: a changelevel keeps it
// connected, a game started from the menu or by "map" comes after a disconnect - EngineClientConnected). (Not
// ClientDisconnect: going back to the menu shuts the server down without calling the plugin's.) The menu's own co-op
// games (local splitscreen too) never set it.
static bool g_playSoloPending = false;
static DWORD g_playSoloPendingAt = 0;   // GetTickCount when the button set it (0: the launch's, no expiry)
static bool g_playSoloSession = false;
static bool g_playSoloClientLeft = false;   // a client left the server during Play Solo's game (ClientDisconnect)
static void PlaySoloMark(DWORD at) { g_playSoloPending = true; g_playSoloPendingAt = at; }
// The local client is connected (engine.dll CEngineClient slot 26 IsConnected: "call GetBaseLocalClient; xor ecx, ecx;
// cmp [eax+68h], 2; setge al; ret" - signon state >= connected): 1 / 0, -1 when the code is not as expected
static int EngineClientConnected() {
    HMODULE en = GetModuleHandleA("engine.dll");
    CreateInterfaceFn ci = en ? (CreateInterfaceFn)GetProcAddress(en, "CreateInterface") : nullptr;
    void* ec = ci ? ci("VEngineClient015", nullptr) : nullptr;
    if (!ec) return -1;
    static const unsigned char kTail[10] = { 0x33, 0xC9, 0x83, 0x78, 0x68, 0x02, 0x0F, 0x9D, 0xC0, 0xC3 };
    __try {
        const unsigned char* fn = static_cast<const unsigned char*>((*reinterpret_cast<void***>(ec))[26]);
        if (fn[0] != 0xE8 || memcmp(fn + 5, kTail, sizeof(kTail)) != 0) return -1;
        return reinterpret_cast<bool(__thiscall*)(void*)>((*reinterpret_cast<void***>(ec))[26])(ec) ? 1 : 0;
    } __except (EXCEPTION_EXECUTE_HANDLER) { return -1; }
}

// IVEngineClient slot 108 (+0x1B0) ClientCmd_Unrestricted: the text into the active split slot's command buffer, the
// way the menu's FadeOutStartGame sends "map"/"ss_map" ("push ebp; mov ebp, esp; mov eax, [split state]; mov eax,
// [eax+30h]" - the active slot). false when the code is not as expected (nothing sent)
static bool ClientCmdUnrestricted(const char* text) {
    HMODULE en = GetModuleHandleA("engine.dll");
    CreateInterfaceFn ci = en ? (CreateInterfaceFn)GetProcAddress(en, "CreateInterface") : nullptr;
    void* ec = ci ? ci("VEngineClient015", nullptr) : nullptr;
    if (!ec) return false;
    static const unsigned char kHead[4] = { 0x55, 0x8B, 0xEC, 0xA1 };
    static const unsigned char kSlot[3] = { 0x8B, 0x40, 0x30 };
    __try {
        void* f = (*reinterpret_cast<void***>(ec))[108];
        const unsigned char* fn = static_cast<const unsigned char*>(f);
        if (memcmp(fn, kHead, 4) != 0 || memcmp(fn + 8, kSlot, 3) != 0) return false;
        reinterpret_cast<void(__thiscall*)(void*, const char*)>(f)(ec, text);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
}
// IVEngineClient slot 104 (+0x1A0) ExecuteClientCmd: the text into the command buffer and the buffer run now ("push ebp;
// mov ebp, esp; mov eax, [ebp+8]; push 0; push eax; call" - Cbuf_AddText, "\n", Cbuf_Execute). false when not as expected
static bool ClientCmdNow(const char* text) {
    HMODULE en = GetModuleHandleA("engine.dll");
    CreateInterfaceFn ci = en ? (CreateInterfaceFn)GetProcAddress(en, "CreateInterface") : nullptr;
    void* ec = ci ? ci("VEngineClient015", nullptr) : nullptr;
    if (!ec) return false;
    static const unsigned char kHead[10] = { 0x55, 0x8B, 0xEC, 0x8B, 0x45, 0x08, 0x6A, 0x00, 0x50, 0xE8 };
    __try {
        void* f = (*reinterpret_cast<void***>(ec))[104];
        if (memcmp(f, kHead, sizeof(kHead)) != 0) return false;
        reinterpret_cast<void(__thiscall*)(void*, const char*)>(f)(ec, text);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
}

// The local client's sign-on state (the engine's CClientState +0x68, as EngineClientConnected's code reads it: 6 = fully
// in the game), -1 when the code is not as expected
static int EngineClientSignon() {
    HMODULE en = GetModuleHandleA("engine.dll");
    CreateInterfaceFn ci = en ? (CreateInterfaceFn)GetProcAddress(en, "CreateInterface") : nullptr;
    void* ec = ci ? ci("VEngineClient015", nullptr) : nullptr;
    if (!ec) return -1;
    static const unsigned char kTail[10] = { 0x33, 0xC9, 0x83, 0x78, 0x68, 0x02, 0x0F, 0x9D, 0xC0, 0xC3 };
    __try {
        unsigned char* fn = static_cast<unsigned char*>((*reinterpret_cast<void***>(ec))[26]);
        if (fn[0] != 0xE8 || memcmp(fn + 5, kTail, sizeof(kTail)) != 0) return -1;
        typedef char*(__cdecl* GetBaseLocalClientFn)();
        char* cl = reinterpret_cast<GetBaseLocalClientFn>(fn + 5 + *reinterpret_cast<int*>(fn + 1))();
        return cl ? *reinterpret_cast<int*>(cl + 0x68) : -1;
    } __except (EXCEPTION_EXECUTE_HANDLER) { return -1; }
}

static void SettingsCommand(const char* cmd);
static void ReportDialogCommand(const char* cmd, unsigned int from);
static bool SettingOn(const char* key);
static void AchCheatsApply();
static bool g_soloPageOpened = false;   // the Play Solo page was opened once this session (SoloOptionsDescribe has work)
static void SoloOptionsDescribe(unsigned int from);
static void SoloOptionsOpen(char* cmd);
static void SoloGuideOpen(char* cmd);
static void SoloResetAsk(unsigned int from);

// the "command" string of a menu button's message (KeyValues "Command" { command = "..." }), writable; null if none
static char* MessageCommand(void* kv) {
    __try {
        if (!kv) return nullptr;
        void* sub = *reinterpret_cast<void**>(reinterpret_cast<char*>(kv) + 24);
        if (!sub) return nullptr;
        if (*(reinterpret_cast<char*>(sub) + 16) != 1) return nullptr;   // TYPE_STRING
        return *reinterpret_cast<char**>(reinterpret_cast<char*>(sub) + 4);
    } __except (EXCEPTION_EXECUTE_HANDLER) { return nullptr; }
}

static void CoopChambersMessage(char* cmd);

static void __fastcall HookPostMessage(void* self, void* /*edx*/, unsigned int target, void* kv, unsigned int from, float delay) {
    char* cmd = MessageCommand(kv);
    CoopChambersMessage(cmd);   // (the community menu's buttons; first, so a "SoloCoopChambers" becomes the game's command)
    if (cmd && strcmp(cmd, "SoloCoopStart") == 0 && GetTickCount() - g_soloStartTick > 3000) {
        g_soloStartTick = GetTickCount();
        // no progress file yet: calibration first (like a new co-op player). The script creates the file on the
        // first hub visit (progress.nut, SoloProgressLoaded).
        char path[kPathU8];
        ProgressPath(path, sizeof(path));
        bool fresh = !FileExistsU8(path);
        Log(fresh ? "menu: solo co-op start (no progress yet -> calibration)" : "menu: solo co-op start (hub)");
        PlaySoloMark(g_soloStartTick ? g_soloStartTick : 1);
        ServerCommand("exec solo\n");
        ServerCommand(fresh ? "ss_map mp_coop_start\n" : "ss_map mp_coop_lobby_3\n");
    } else if (cmd && strcmp(cmd, "SoloOptionsPage") == 0) {
        SoloOptionsOpen(cmd);   // becomes "KeyboardMouse" for the Options dialog
    } else if (cmd && strcmp(cmd, "SoloGuidePage") == 0) {
        SoloGuideOpen(cmd);     // becomes "KeyboardMouse" for the pause menu (InGameMainMenu opens the dialog itself)
    } else if (cmd && strncmp(cmd, "SoloSet:", 8) == 0) {
        SettingsCommand(cmd + 8);
    } else if (cmd && strcmp(cmd, "SoloResetAsk") == 0) {
        SoloResetAsk(from);     // Options > Play Solo > Reset Play Solo: the game's message box asks first
    } else if (cmd && strncmp(cmd, "SoloReport", 10) == 0) {
        ReportDialogCommand(cmd, from);   // the bug report window's buttons
    }
    // a control of the Play Solo page was moved to ("OnHybridButtonNavigatedTo", sent from the control) or used: its
    // description on the right
    if (from && g_soloPageOpened) SoloOptionsDescribe(from);
    g_origPostMessage(self, target, kv, from, delay);
}

// ---- localization: resource/solo/solo_<language>.txt (tools/lang.py) ----
// localize.dll's ILocalize (Localize_001; CLocalize vtable checked in the disassembly: 8 AddFile - it holds the
// "%language%" and "Full paths not allowed" strings - and 10 Find, which calls FindIndex (slot 14) and returns NULL for
// an unknown token). AddFile with %language% puts the English file down first and the game language's over it, so a
// language without a file of its own shows English; the plugin loads the English file itself too if Solo_Lang is
// still missing. "-solo_lang en|ko" on the command line loads that language's file over the game's (for testing).
// The engine draws the #Solo_* tokens (menu button, stack box, countdown lesson, swap label); the scripts get the
// winner as ::SoloLang (SoloPushScriptState) and pick their own text by it (solo/chat.nut SoloL).
static bool g_langEn = false;
static void* LocalizeIface() {
    HMODULE lm = GetModuleHandleA("localize.dll");
    CreateInterfaceFn ci = lm ? (CreateInterfaceFn)GetProcAddress(lm, "CreateInterface") : nullptr;
    return ci ? ci("Localize_001", nullptr) : nullptr;
}
typedef bool(__thiscall * LocAddFileFn)(void*, const char*, const char*, bool);
typedef wchar_t*(__thiscall * LocFindFn)(void*, const char*);
// "-solo_lang en|ko" on the command line, or null
static const char* ForcedLang() {
    const char* cl = GetCommandLineA();
    const char* force = cl ? strstr(cl, "-solo_lang ") : nullptr;
    if (!force) return nullptr;
    force += 11;
    if (_strnicmp(force, "en", 2) == 0) return "english";
    if (_strnicmp(force, "ko", 2) == 0) return "korean";
    return nullptr;
}
// The mod's own tokens (#Solo_*) only: no game token is in these files, so loading them changes nothing outside solo
// play (the game tokens solo play words differently are in solo_session_<language>.txt: LangSolo).
static void LoadLocalization() {
    void* loc = LocalizeIface();
    if (!loc) { Log("lang: Localize_001 missing - mod text stays as #tokens"); return; }
    void** vt = *reinterpret_cast<void***>(loc);
    LocAddFileFn addFile = reinterpret_cast<LocAddFileFn>(vt[8]);
    LocFindFn find = reinterpret_cast<LocFindFn>(vt[10]);
    __try {
        addFile(loc, "resource/solo/solo_%language%.txt", "GAME", false);
        if (!find(loc, "Solo_Lang")) addFile(loc, "resource/solo/solo_english.txt", "GAME", false);
        if (const char* force = ForcedLang()) {
            char path[64];
            _snprintf_s(path, sizeof(path), _TRUNCATE, "resource/solo/solo_%s.txt", force);
            addFile(loc, path, "GAME", false);
        }
        const wchar_t* lang = find(loc, "Solo_Lang");
        g_langEn = !(lang && lang[0] == L'k');
        Log(!lang ? "lang: resource/solo/solo_english.txt did not load - English" : g_langEn ? "lang: English" : "lang: Korean");
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("lang: localize call faulted"); }
}
// Game tokens that solo play words its own way (Portal2UI_GoToCalibrationConfMsg: entering calibration resets the Play
// Solo run, tools/lang.py SESSION_TOKENS): put over the game's text while solo play is on (SoloActivate), and the game's
// own menu text file loaded again when it ends (AddFile puts a file's tokens over the ones already loaded), so an
// ordinary co-op game shows the game's words.
static bool g_langSoloOn = false;
static void LangSolo(bool on) {
    if (on == g_langSoloOn) return;
    void* loc = LocalizeIface();
    if (!loc) return;
    LocAddFileFn addFile = reinterpret_cast<LocAddFileFn>((*reinterpret_cast<void***>(loc))[8]);
    __try {
        if (on) {
            addFile(loc, "resource/solo/solo_session_%language%.txt", "GAME", false);
            if (const char* force = ForcedLang()) {
                char path[64];
                _snprintf_s(path, sizeof(path), _TRUNCATE, "resource/solo/solo_session_%s.txt", force);
                addFile(loc, path, "GAME", false);
            }
        } else {
            addFile(loc, "resource/basemodui_%language%.txt", "GAME", false);
        }
        g_langSoloOn = on;
        Log(on ? "lang: solo play's wording of game text on" : "lang: game text back to the game's own");
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("lang: localize call faulted"); }
}

// ---- Workshop co-op chambers, solo: the community menu's "Play Co-op Chambers Solo" (puzzlemakermenu.res) ----
// The button's command "SoloCoopChambers" becomes the game's own "PlayCoopChambers": the same chamber list
// (CCommunityMapDialog in co-op mode) opens, and this list is marked as Play Solo's (g_coopChambersSolo, until one of
// the menu's other list buttons opens it the game's way). The list's Play on a co-op chamber normally starts the online
// partner flow (a "playonline" lobby, mode coop_community); for Play Solo's list it goes the single player chamber way
// instead - the file is downloaded if needed (the game's wait box) - and where that would launch the map, the plugin
// starts Play Solo on it: the map as two-player (cm_is_current_community_map_coop 1 - server.dll gives a map two
// slots only for an mp_coop_ name or this cvar), "ss_map workshop\<file>\<name>". The cvar goes back to 0 at the
// first menu message after that game is over (the local client not connected), so later single player maps open as
// one-player again.
static bool g_coopChambersSolo = false;
static std::string g_wsLaunchMap;              // the map the community menu's list started, and its file number
static unsigned long long g_wsLaunchId = 0;
static bool g_cmCoopSet = false;        // the plugin turned cm_is_current_community_map_coop on
static unsigned int g_coopChamberLo = 0, g_coopChamberHi = 0;   // the chamber whose Play went the single player way
static bool g_coopChamberPending = false;
static unsigned char* g_coopPlayTramp = nullptr;
static unsigned char* g_chamberLaunchTramp = nullptr;
typedef void(__thiscall* ChamberPlayFn)(void* self, unsigned int lo, unsigned int hi);
typedef void(__thiscall* ChamberStartFn)(void* self, unsigned int lo, unsigned int hi, int arg);
typedef void*(__thiscall* MapNameFn)(void* self, void* out, unsigned int lo, unsigned int hi);
typedef void*(__cdecl* BaseModPanelGetFn)();
typedef void(__thiscall* SetCommunityMapIdFn)(void* panel, unsigned int lo, unsigned int hi);
static ChamberStartFn g_chamberStart = nullptr;
static MapNameFn g_chamberMapName = nullptr;
static BaseModPanelGetFn g_baseModPanelGet = nullptr;
static SetCommunityMapIdFn g_setCommunityMapId = nullptr;
static void CoopSetCommunityMapId(unsigned int lo, unsigned int hi) {
    if (!g_baseModPanelGet || !g_setCommunityMapId) return;
    __try {
        void* panel = g_baseModPanelGet();
        if (panel) g_setCommunityMapId(panel, lo, hi);
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("menu: SetCurrentCommunityMapID faulted"); }
}
static unsigned char* ExecAlloc(size_t n);
static void ExecSeal(void* p, size_t n);
static bool HudWrite(char* at, const unsigned char* with, size_t n);

// the game's map name of a chamber file into out ("" when none): a CUtlString the game builds, freed by its allocator
static void CoopChamberMapName(void* self, unsigned int lo, unsigned int hi, char* out, size_t size) {
    unsigned int str[8] = { 0 };
    out[0] = 0;
    __try {
        g_chamberMapName(self, str, lo, hi);
        const char* p = reinterpret_cast<const char*>(static_cast<size_t>(str[0]));
        if (p) strncpy_s(out, size, p, _TRUNCATE);
    } __except (EXCEPTION_EXECUTE_HANDLER) { out[0] = 0; }
    if (str[0] && static_cast<int>(str[2]) >= 0) {
        HMODULE t0 = GetModuleHandleA("tier0.dll");
        void** alloc = t0 ? reinterpret_cast<void**>(GetProcAddress(t0, "g_pMemAlloc")) : nullptr;
        __try {
            if (alloc && *alloc) {
                void* a = *alloc;
                reinterpret_cast<void(__thiscall*)(void*, void*)>((*reinterpret_cast<void***>(a))[5])(a, reinterpret_cast<void*>(static_cast<size_t>(str[0])));
            }
        } __except (EXCEPTION_EXECUTE_HANDLER) {}
    }
}

static void CoopChamberLaunchSolo(void* self, unsigned int lo, unsigned int hi) {
    // the map's name as the game builds it for a co-op chamber ("workshop/<file>/<name>")
    char name[MAX_PATH];
    CoopChamberMapName(self, lo, hi, name, sizeof(name));
    std::string map = name;
    for (char& c : map) if (c == '/') c = '\\';   // (the name the game itself shows for a Workshop map)
    if (map.empty() || map.find_first_of("\";\n\r") != std::string::npos) { Log("menu: co-op chamber solo - no map name for that file"); return; }
    char m[400];
    _snprintf_s(m, sizeof(m), _TRUNCATE, "menu: co-op chamber %llu solo -> %s",
        (static_cast<unsigned long long>(hi) << 32) | lo, map.c_str());
    Log(m);
    CoopSetCommunityMapId(lo, hi);
    g_soloStartTick = GetTickCount();
    PlaySoloMark(g_soloStartTick ? g_soloStartTick : 1);
    g_wsLaunchMap = map;
    g_wsLaunchId = (static_cast<unsigned long long>(hi) << 32) | lo;
    g_cmCoopSet = true;
    ServerCommand("exec solo\n");
    ServerCommand("cm_is_current_community_map_coop 1\n");
    ServerCommand(("ss_map " + map + "\n").c_str());
}
// the list's co-op Play: Play Solo's list takes the single player way (download, then ChamberLaunchHook)
static void __fastcall CoopChamberPlayHook(void* self, void*, unsigned int lo, unsigned int hi) {
    if (!g_coopChambersSolo || !g_chamberStart) {
        reinterpret_cast<ChamberPlayFn>(g_coopPlayTramp)(self, lo, hi);
        return;
    }
    CoopSetCommunityMapId(lo, hi);
    g_coopChamberLo = lo; g_coopChamberHi = hi; g_coopChamberPending = true;
    g_chamberStart(self, lo, hi, 0);
}
// the single player way's launch (after the download): Play Solo's chamber starts solo, any other the game's way
static void __fastcall ChamberLaunchHook(void* self, void*, unsigned int lo, unsigned int hi) {
    if (g_coopChamberPending && lo == g_coopChamberLo && hi == g_coopChamberHi && g_coopChambersSolo) {
        g_coopChamberPending = false;
        CoopChamberLaunchSolo(self, lo, hi);
        return;
    }
    reinterpret_cast<ChamberPlayFn>(g_chamberLaunchTramp)(self, lo, hi);
}
// a detour of a function's first n bytes (whole instructions, no relative ones) to `to`; the trampoline runs the rest
static unsigned char* MenuDetour(char* at, int n, void* to) {
    unsigned char* t = ExecAlloc(32);
    if (!t) return nullptr;
    memcpy(t, at, n);
    t[n] = 0xE9;
    const int back = static_cast<int>((at + n) - reinterpret_cast<char*>(t + n + 5));
    memcpy(t + n + 1, &back, 4);
    ExecSeal(t, 32);
    unsigned char jmp[5] = { 0xE9 };
    const int rel = static_cast<int>(reinterpret_cast<char*>(to) - (at + 5));
    memcpy(jmp + 1, &rel, 4);
    return HudWrite(at, jmp, 5) ? t : nullptr;
}
static bool CoopChambersHook() {
    static int state = 0;   // 0 not tried, 1 hooked, -1 failed
    if (state) return state > 0;
    char* play = Sig(SIG_CoopChamberPlay);
    if (!play) { state = -1; return false; }
    state = -1;
    char* start = RelTarget(play + 0x31);
    char* name = RelTarget(play + 0x4A);
    static const unsigned char kPlay[6] = { 0x55, 0x8B, 0xEC, 0x83, 0xEC, 0x10 };              // push ebp; mov ebp, esp; sub esp, 10h
    static const unsigned char kLaunch[9] = { 0x55, 0x8B, 0xEC, 0x81, 0xEC, 0x0C, 0x02, 0x00, 0x00 };   // ...; sub esp, 20Ch
    __try {
        if ((unsigned char)play[0x13] != 0xE8 || (unsigned char)play[0x1A] != 0xE8 ||
            (unsigned char)play[0x30] != 0xE8 || (unsigned char)play[0x49] != 0xE8 || (unsigned char)start[0x165] != 0xE8) {
            Log("menu: the chamber list's Play is not as expected - no Play Co-op Chambers Solo"); return false;
        }
        char* launch = RelTarget(start + 0x166);
        if (memcmp(play, kPlay, 6) != 0 || memcmp(launch, kLaunch, 9) != 0) {
            Log("menu: the chamber list's Play is not as expected - no Play Co-op Chambers Solo"); return false;
        }
        g_baseModPanelGet = reinterpret_cast<BaseModPanelGetFn>(RelTarget(play + 0x14));
        g_setCommunityMapId = reinterpret_cast<SetCommunityMapIdFn>(RelTarget(play + 0x1B));
        g_chamberStart = reinterpret_cast<ChamberStartFn>(start);
        g_chamberMapName = reinterpret_cast<MapNameFn>(name);
        g_chamberLaunchTramp = MenuDetour(launch, 9, reinterpret_cast<void*>(&ChamberLaunchHook));
        if (!g_chamberLaunchTramp) { Log("menu: chamber launch hook failed"); return false; }
        g_coopPlayTramp = MenuDetour(play, 6, reinterpret_cast<void*>(&CoopChamberPlayHook));
        if (!g_coopPlayTramp) { Log("menu: co-op chamber Play hook failed"); return false; }
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("menu: co-op chamber hooks faulted"); return false; }
    state = 1;
    Log("menu: Play Co-op Chambers Solo hooked");
    return true;
}
static void CoopChambersMessage(char* cmd) {
    // the cvar back off once the game it was for is over (any menu message with no game running)
    if (g_cmCoopSet && EngineClientConnected() == 0 && !(cmd && strcmp(cmd, "SoloCoopChambers") == 0) && GetTickCount() - g_soloStartTick > 15000) {
        g_cmCoopSet = false;
        ServerCommand("cm_is_current_community_map_coop 0\n");
        Log("menu: cm_is_current_community_map_coop back to 0");
    }
    if (!cmd) return;
    if (strcmp(cmd, "SoloCoopChambers") == 0) {
        if (CoopChambersHook()) {
            g_coopChambersSolo = true;
            g_coopChamberPending = false;
            Log("menu: co-op chamber list for Play Solo");
        }
        strcpy_s(cmd, strlen("SoloCoopChambers") + 1, "PlayCoopChambers");   // (same length: the message's own buffer)
    } else if (strcmp(cmd, "PlayCoopChambers") == 0 || strcmp(cmd, "PlayTestChambers") == 0 || strcmp(cmd, "MyChambers") == 0) {
        g_coopChambersSolo = false;
        g_coopChamberPending = false;
    }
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
    char dll[kPathU8] = {0};
    HMODULE self = nullptr;
    GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
        reinterpret_cast<LPCSTR>(&ProgressPath), &self);
    ModuleFileU8(self, dll, sizeof(dll));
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
    char path[kPathU8], buf[256] = {0}, clean[256], line[400];
    ProgressPath(path, sizeof(path));
    FILE* f = nullptr;
    if ((f = FileOpenU8(path, "rb")) != nullptr) { fread(buf, 1, sizeof(buf) - 1, f); fclose(f); }
    SanitizeNumbers(buf, clean, sizeof(clean));
    _snprintf_s(line, sizeof(line), _TRUNCATE, "script SoloProgressLoaded(\"%s\")\n", clean);
    ServerCommand(line);
}

static void ProgressSet(const CCommand& args) {
    char joined[256] = {0}, clean[256], path[kPathU8];
    size_t n = 0;
    for (int i = 1; i < args.argc && n < sizeof(joined) - 2; i++) {
        for (const char* p = args.argv[i]; p && *p && n < sizeof(joined) - 2; p++) joined[n++] = *p;
        joined[n++] = ' ';
    }
    joined[n] = 0;
    SanitizeNumbers(joined, clean, sizeof(clean));
    ProgressPath(path, sizeof(path));
    FILE* f = nullptr;
    if ((f = FileOpenU8(path, "wb")) != nullptr) {
        fputs(clean, f); fclose(f);
        char msg[400]; _snprintf_s(msg, sizeof(msg), _TRUNCATE, "progress saved: %s", clean); Log(msg);
    } else Log("progress save FAILED");
}

// ---- the hub scoreboard (steps taken, portals placed, portals traveled, hugs) kept across maps ----
// The game keeps these in CPortalMPStats (server.dll), made when a map starts and deleted when it ends, so every map
// (the hub included) began at 0. Online co-op sent each player's saved numbers on connect ("mp_stats_data"); in
// splitscreen nothing comes back. The plugin keeps the totals in <Portal 2>\portal2\SAVE\solo_coop_stats.txt:
// "steps0 steps1 placed0 placed1 traveled0 traveled1 hugs" (index = team - 2, so the numbers stay with the robot
// through a swap, which trades teams). The scripts turn it on per map in splitscreen ("solo_mpstats_on", solo/
// progress.nut): the saved totals go into the new stats object, then the game's own counting goes on from there and
// changes are written back (at most every few seconds, and at the map's end). Older numbers sent by the client
// ("mp_stats_data") are dropped while it is on.
//   CPortalMPStats: +0x20 m_rgPlayerSteps[2], +0x28 m_rgPortalsPlaced[2], +0x30 m_rgPortalsTraveled[2],
//                   +0x38 m_iTeamTaunts_Hug (networked through the stats entity: SIG_MpStatsModify marks it changed)
static const int kMpStatN = 7;
static const int kMpStatOff[kMpStatN] = { 0x20, 0x24, 0x28, 0x2C, 0x30, 0x34, 0x38 };
static int g_mpStats[kMpStatN] = {0};          // the totals (saved file, then the game's counts)
static bool g_mpStatsLoaded = false;
static bool g_mpStatsOn = false;               // this map: the scripts said splitscreen
static char* g_mpStatsObj = nullptr;           // the stats object the totals went into
static bool g_mpStatsDirty = false;
static ULONGLONG g_mpStatsSavedAt = 0;
static const ULONGLONG kMpStatsSaveMs = 5000;

static void MpStatsPath(char* out, size_t size) {
    ProgressPath(out, size);
    char* s = strrchr(out, '\\');
    if (s) _snprintf_s(s + 1, size - (s + 1 - out), _TRUNCATE, "solo_coop_stats.txt");
}
static void MpStatsLoad() {
    if (g_mpStatsLoaded) return;
    g_mpStatsLoaded = true;
    char path[kPathU8], buf[256] = {0}, clean[256];
    MpStatsPath(path, sizeof(path));
    FILE* f = nullptr;
    if ((f = FileOpenU8(path, "rb")) != nullptr) { fread(buf, 1, sizeof(buf) - 1, f); fclose(f); }
    SanitizeNumbers(buf, clean, sizeof(clean));
    const char* p = clean;
    for (int i = 0; i < kMpStatN; i++) {
        g_mpStats[i] = *p ? atoi(p) : 0;
        while (*p && *p != ' ') p++;
        while (*p == ' ') p++;
    }
    char m[200];
    _snprintf_s(m, sizeof(m), _TRUNCATE, "mpstats: loaded steps %d/%d placed %d/%d traveled %d/%d hugs %d",
        g_mpStats[0], g_mpStats[1], g_mpStats[2], g_mpStats[3], g_mpStats[4], g_mpStats[5], g_mpStats[6]);
    Log(m);
}
static void MpStatsSave() {
    char path[kPathU8], line[160];
    MpStatsPath(path, sizeof(path));
    _snprintf_s(line, sizeof(line), _TRUNCATE, "%d %d %d %d %d %d %d",
        g_mpStats[0], g_mpStats[1], g_mpStats[2], g_mpStats[3], g_mpStats[4], g_mpStats[5], g_mpStats[6]);
    FILE* f = nullptr;
    if ((f = FileOpenU8(path, "wb")) != nullptr) { fputs(line, f); fclose(f); g_mpStatsDirty = false; }
    else Log("mpstats: save FAILED");
    g_mpStatsSavedAt = GetTickCount64();
}
static void MpStatsWrite(char* obj) {
    typedef int*(__thiscall * ModifyFn)(void* array, int index);
    auto modify = reinterpret_cast<ModifyFn>(Sig(SIG_MpStatsModify));
    for (int i = 0; i < kMpStatN; i++) {
        int* at = modify(obj + kMpStatOff[i], 0);   // (it returns array + index * 4)
        if (at) *at = g_mpStats[i];
    }
}
static void MpStatsFrame() {
    if (!g_mpStatsOn) return;
    char** global = reinterpret_cast<char**>(SigAbs(SIG_MpStatsGlobal));
    if (!global || !Sig(SIG_MpStatsModify)) return;
    char* obj = *global;
    if (!obj) return;
    bool reset = obj != g_mpStatsObj;
    if (!reset) {
        int cur[kMpStatN];
        bool changed = false;
        for (int i = 0; i < kMpStatN; i++) {
            cur[i] = *reinterpret_cast<int*>(obj + kMpStatOff[i]);
            if (cur[i] < g_mpStats[i]) reset = true;   // counted from 0 again: put the totals back
            else if (cur[i] != g_mpStats[i]) changed = true;
        }
        if (!reset && changed) { memcpy(g_mpStats, cur, sizeof(cur)); g_mpStatsDirty = true; }
    }
    if (reset) {
        MpStatsWrite(obj);
        if (g_mpStatsObj != obj) Log("mpstats: totals put into this map's scoreboard");
        else Log("mpstats: the scoreboard was reset - totals put back");
        g_mpStatsObj = obj;
    }
    if (g_mpStatsDirty && GetTickCount64() - g_mpStatsSavedAt >= kMpStatsSaveMs) MpStatsSave();
}
static void MpStatsShutdown() {
    if (g_mpStatsDirty) MpStatsSave();
    g_mpStatsOn = false;
    g_mpStatsObj = nullptr;
}

// ---- Options > Play Solo > Reset Play Solo: what solo play kept about the player, gone ----
// The progress file (course masks, no-swap badges, the hub's seen flags, the achievement state) and the hub scoreboard
// file. Without a progress file the next Play Solo starts at calibration, like a new player (SoloCoopStart). Settings and
// keys stay; the game's own achievements and co-op progress were never the mod's to touch. Each file is kept once as
// <name>.bak, in case one was reset by mistake. The scripts of a solo map hold the progress while it runs (and would write
// it back), so a reset asked for during one ends that game first and runs at its LevelShutdown (g_resetPending).
static bool g_resetPending = false;
static void SoloResetMove(const char* path) {
    char bak[kPathU8 + 16];
    _snprintf_s(bak, sizeof(bak), _TRUNCATE, "%s.bak", path);
    if (!FileExistsU8(path)) return;
    if (!FileMoveU8(path, bak) && !FileDeleteU8(path)) {
        char m[kPathU8]; _snprintf_s(m, sizeof(m), _TRUNCATE, "reset: could not remove %s", path); Log(m);
    }
}
static void SoloResetFiles() {
    char path[kPathU8];
    ProgressPath(path, sizeof(path));
    SoloResetMove(path);
    MpStatsPath(path, sizeof(path));
    SoloResetMove(path);
    memset(g_mpStats, 0, sizeof(g_mpStats));
    g_mpStatsLoaded = false;
    g_mpStatsDirty = false;
    g_resetPending = false;
    Log("reset: Play Solo reset - progress, badges, achievement state and hub scoreboard cleared");
}

// ---- bug report (F8): the mod's log lines from a map the player picks ----
// The console log (solo_console.log) holds everything the console printed - chat, other engine output, weeks of
// sessions - so it is not something to ask players to post. F8 (SoloCmd_Report) prints its state lines, ends them with
// "[SOLO-REPORT] end <id>" and sends (cmd1) solo_report_write <id>. The report window opens at once on its first page:
// the last maps in the log (ReportScan; "[SOLO] mapspawn on" starts one, a map loaded again right after itself stays
// one entry). Once the end line is in the log (GameFrame tries again), ReportWrite keeps for each of those maps only
// the mod's own lines ("[SOLO...") and script errors (compile errors, AN ERROR HAS OCCURED blocks), with Windows user
// names in paths masked. Nothing is written or sent until the window's Save (ReportBuild, ReportNoticeFrame): then the
// picked map's lines and the player's note go to the report server and into portal2/solo_report.txt (and onto the
// Desktop if sending fails).
// Answers with: script SoloReportWritten(<1 found | 0 cut without the end line>, <lines of the newest map>)
static char g_reportId[32] = {0};
static bool g_reportBusy = false;      // F8 pressed: the log is not cut into maps yet
static std::string g_reportNote;      // the note while the save notice runs (ReportNoticeFrame)
static bool g_reportFound = true;      // the state dump's end line was in the log
static int g_reportPick = 0;           // the map picked on the window's first page (0: the newest)
static const int SOLO_REPORT_MAPS = 8;
struct ReportMap { std::string map; size_t start, stop; std::vector<std::string> lines; };
static std::vector<ReportMap> g_reportMaps;   // newest first
static void ReportDialogOpen();
static int g_reportTries = 0;                     // GameFrame retries while the end line is not in the log yet
static const int SOLO_REPORT_TRIES = 90;          // every 4 ticks: about 6 s at 60 ticks/s
static const long long SOLO_REPORT_TAIL = 32LL << 20;   // read at most the log's last 32 MB
static const long long SOLO_REPORT_PEEK = 1LL << 20;    // while waiting for the end line: only the last 1 MB is looked at
static const long long SOLO_LOG_ROTATE = 64LL << 20;    // a log past this at game start is moved aside (SoloLogRotate)
static const size_t SOLO_REPORT_SEND_MAX = 900 * 1024;  // the report server takes 1 MB at most (server/report MAX_BYTES)

static void GameDirFile(const char* rel, char* out, size_t size) {
    char dll[kPathU8] = {0};
    HMODULE self = nullptr;
    GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
        reinterpret_cast<LPCSTR>(&GameDirFile), &self);
    ModuleFileU8(self, dll, sizeof(dll));
    for (int up = 0; up < 3; up++) { char* s = strrchr(dll, '\\'); if (s) *s = 0; }   // ...\update\addons\x.dll -> ...\Portal 2
    _snprintf_s(out, size, _TRUNCATE, "%s\\portal2\\%s", dll, rel);
}

static bool StartsWith(const std::string& s, const char* p) { return s.compare(0, strlen(p), p) == 0; }

// "...\Users\name\..." / ".../users/name/..." / "\\Users\\name" / "/home/name/..." -> "...\Users\***\..."
// A name runs to the next path separator or quote (it may hold spaces: "John Doe").
static void MaskUserNames(std::string& s) {
    auto sep = [](char c) { return c == '\\' || c == '/'; };
    for (size_t i = 0; i < s.size(); i++) {
        if (!sep(s[i])) continue;
        size_t w = i + 1;
        while (w < s.size() && sep(s[w])) w++;   // (a doubled separator: "C:\\Users\\name")
        size_t len = 0;
        if (_strnicmp(s.c_str() + w, "users", 5) == 0) len = 5;
        else if (_strnicmp(s.c_str() + w, "home", 4) == 0) len = 4;
        if (!len || w + len >= s.size() || !sep(s[w + len])) continue;
        size_t a = w + len;
        while (a < s.size() && sep(s[a])) a++;
        size_t b = a;
        while (b < s.size() && !sep(s[b]) && s[b] != '"' && s[b] != '\'') b++;
        if (b > a) s.replace(a, b - a, "***");
        i = a + 2;
    }
}

// portal2/SAVE holds the mod's progress, stats and settings files; a PC that never saved a game has none
static void SoloSaveDirMake() {
    char path[kPathU8];
    GameDirFile("SAVE", path, sizeof(path));
    if (DirMakeU8(path)) Log("save: made portal2/SAVE");
}

// The log keeps growing over every session (con_logfile appends): at game start (the plugin's Load, before solo.cfg
// opens it) a log past SOLO_LOG_ROTATE is moved to solo_console.old.log, the one before it dropped.
static void SoloLogRotate() {
    char path[kPathU8], old[kPathU8];
    GameDirFile("solo_console.log", path, sizeof(path));
    GameDirFile("solo_console.old.log", old, sizeof(old));
    WIN32_FILE_ATTRIBUTE_DATA a;
    if (!GetFileAttributesExW(PathW(path).c_str(), GetFileExInfoStandard, &a)) return;
    const long long size = ((long long)a.nFileSizeHigh << 32) | a.nFileSizeLow;
    if (size <= SOLO_LOG_ROTATE) return;
    Log(FileMoveU8(path, old) ? "log: solo_console.log was too big - moved to solo_console.old.log"
                                                          : "log: solo_console.log is too big but could not be moved");
}

// the log's last `tail` bytes (64-bit offsets: a log past 2 GB is read too)
static void ReportReadLog(std::string& text, long long tail = SOLO_REPORT_TAIL) {
    char logPath[kPathU8];
    GameDirFile("solo_console.log", logPath, sizeof(logPath));
    text.clear();
    FILE* f = nullptr;
    if ((f = FileOpenU8(logPath, "rb")) == nullptr) return;
    _fseeki64(f, 0, SEEK_END);
    const long long size = _ftelli64(f);
    if (size <= 0) { fclose(f); return; }
    const long long from = size > tail ? size - tail : 0;
    _fseeki64(f, from, SEEK_SET);
    text.resize((size_t)(size - from));
    text.resize(fread(&text[0], 1, text.size(), f));
    fclose(f);
}

// the last SOLO_REPORT_MAPS maps in the log before stop, newest first
static void ReportScan(const std::string& text, size_t stop, std::vector<ReportMap>& out) {
    out.clear();
    static const char* kMark = "[SOLO] mapspawn on ";
    const size_t markLen = strlen(kMark);
    size_t end = stop;   // where the map found next ends: the start of the one after it
    while (end > 0) {
        size_t at = text.rfind(kMark, end - 1);
        if (at == std::string::npos) break;
        size_t e = text.find_first_of("\r\n", at + markLen);
        if (e == std::string::npos) e = text.size();
        std::string map = text.substr(at + markLen, e - at - markLen);
        if (!out.empty() && out.back().map == map) out.back().start = at;   // loaded again right after itself
        else {
            if ((int)out.size() == SOLO_REPORT_MAPS) break;
            ReportMap m;
            m.map = map; m.start = at; m.stop = end;
            out.push_back(m);
        }
        end = at;
    }
    if (out.empty()) { ReportMap m; m.map = "?"; m.start = 0; m.stop = stop; out.push_back(m); }
}

static void ReportKeep(const std::string& text, size_t start, size_t stop, std::vector<std::string>& kept) {
    kept.clear();
    bool inError = false;
    size_t p = start;
    while (p < stop) {
        size_t e = text.find('\n', p);
        if (e == std::string::npos || e > stop) e = stop;
        std::string line = text.substr(p, e - p);
        p = e + 1;
        if (!line.empty() && line.back() == '\r') line.pop_back();
        bool keep = false;
        if (StartsWith(line, "[SOLO")) { keep = true; inError = false; }
        else if (line.find("AN ERROR HAS OCCURED") != std::string::npos) { keep = true; inError = true; }
        else if (inError && (line.empty() || StartsWith(line, "CALLSTACK") || StartsWith(line, "*FUNCTION") ||
                             StartsWith(line, "LOCALS") || StartsWith(line, "["))) keep = true;
        else {
            inError = false;
            keep = line.find("FAILED to compile") != std::string::npos || line.find(".nut line =") != std::string::npos ||
                   StartsWith(line, "Error running script");
        }
        if (!keep) continue;
        MaskUserNames(line);
        kept.push_back(line);
    }
}

// true once the end line was found (the maps are cut then); with force they are cut anyway
static bool ReportWrite(bool force) {
    std::string text;
    std::string endLine = std::string("[SOLO-REPORT] end ") + g_reportId;
    // the end line comes in at the log's end: look there first (this runs every 4 ticks while waiting), and read the
    // whole tail only once it is in or the wait is over
    if (!force) {
        ReportReadLog(text, SOLO_REPORT_PEEK);
        if (text.rfind(endLine) == std::string::npos) return false;
    }
    ReportReadLog(text);
    size_t endAt = text.rfind(endLine);
    bool found = endAt != std::string::npos;
    if (!found && !force) return false;
    size_t stop = found ? text.find('\n', endAt) : text.size();
    if (stop == std::string::npos) stop = text.size();
    ReportScan(text, stop, g_reportMaps);
    for (ReportMap& m : g_reportMaps) ReportKeep(text, m.start, m.stop, m.lines);
    g_reportFound = found;
    char line[160];
    _snprintf_s(line, sizeof(line), _TRUNCATE, "script if (\"SoloReportWritten\" in getroottable()) SoloReportWritten(%d, %d)\n",
        found ? 1 : 0, (int)g_reportMaps[0].lines.size());
    ServerCommand(line);
    g_reportId[0] = 0;
    g_reportBusy = false;
    return true;
}

static void ReportRequest(const char* id) {
    size_t n = 0;
    for (const char* q = id; q && *q && n < sizeof(g_reportId) - 1; q++) if (*q >= '0' && *q <= '9') g_reportId[n++] = *q;
    g_reportId[n] = 0;
    g_reportTries = 0;
    if (n == 0) return;
    g_reportBusy = true;
    g_reportPick = 0;
    {   // the window's list of maps now (the lines come with ReportWrite)
        std::string text;
        ReportReadLog(text);
        ReportScan(text, text.size(), g_reportMaps);
    }
    ReportWrite(false);   // usually not yet: the log gets the lines a moment later - GameFrame tries again
    ReportDialogOpen();
}

static void ReportFrame() {
    if (!g_reportId[0] || (++g_reportTries & 3)) return;
    ReportWrite(g_reportTries >= SOLO_REPORT_TRIES * 4);
}

// ---- the mod's settings: Options > "Play Solo" (options.res in pak02_dir.vpk) ----
// Stored in <Portal 2>\portal2\SAVE\solo_settings.txt, one "key value" line each. The page is the game's keyboard/mouse
// dialog (BaseModUI KeyboardMouse) on a .res of our own: the Options button sends "SoloOptionsPage", which the menu hook
// turns into the dialog's own "KeyboardMouse" command after building resource/solo/solo_options.res in memory (SoloOptionsRes) and
// arming PatchKbmTitle's hook. That hook sits on the title call in the dialog's constructor, right after the frame base
// stored "Resource/UI/BaseModUI/KeyboardMouse.res" at +0x22e (CBaseModFrame's constructor, 64 chars) and before the
// layout loads from it: it puts our file name there and our title. The dialog's own code still drives the page, so its
// controls stay in the file, hidden (it calls some of them without a null check); its first control, the key list button
// (BtnEditBindings, the one it focuses), is ours to show. A setting is a list button whose entries send
// "SoloSet:<key>=<value>" (caught by the menu hook): the file is written with the current value first, as a list button
// starts on its first entry.
// The scripts get the values at ServerActivate and on every change while a map runs: SoloSettingsLoaded("k=v k=v")
// (solo/settings.nut).
struct SoloSetting {
    const char* key;
    const char* label;            // #token
    const char* desc;             // #token: the page's description on the right while the setting is selected
    const char* values[5];
    const char* tokens[5];
    int count;
    int value;                    // index into values
    bool shown;                   // false: kept in the file, not on the page (binds)
};
static SoloSetting g_settings[] = {
    // the quick ping (a tap of the ping key, the menu's centre): look, or the action its target asks for (AutoPingCommand)
    { "quickping", "#Solo_OptQuickPing", "#Solo_DescQuickPing", { "look", "auto" }, { "#Solo_OptQuickLook", "#Solo_OptQuickAuto" }, 2, 1, true },   // default auto
    { "stackend", "#Solo_OptStackEnd", "#Solo_DescStackEnd", { "keep", "clear" }, { "#Solo_OptStackKeep", "#Solo_OptStackClear" }, 2, 1, true },   // default clear
    // achievement unlocks (off by default; the unlocking itself reads SettingOn("achievements"))
    { "achievements", "#Solo_OptAchievements", "#Solo_DescAchievements", { "off", "on" }, { "#Solo_OptOff", "#Solo_OptOn" }, 2, 0, true },
    // the default key binds went in once (SoloBindsCheck): later the player's own binds (config.cfg) are left alone;
    // 1: the first set, 2: the now key (+solo_now, on SHIFT) added, 3: the stop key held (+solo_stop), 4: the now ping
    // key (+solo_nowmenu, G) and the discard key (solo_stack_clear, V) added
    { "binds", "", "", { "0", "1", "2", "3", "4" }, { "", "", "", "", "" }, 5, 0, false },
};
static const int SOLO_SETTING_COUNT = sizeof(g_settings) / sizeof(g_settings[0]);
static bool g_serverActive = false;   // a map is running (ServerActivate .. LevelShutdown): the scripts can take a push

static void GameDirFile(const char* rel, char* out, size_t size);

static SoloSetting* SettingFind(const char* key) {
    for (int i = 0; i < SOLO_SETTING_COUNT; i++) if (_stricmp(g_settings[i].key, key) == 0) return &g_settings[i];
    return nullptr;
}
// true when a setting is on its value "on" (or "1")
static bool SettingOn(const char* key) {
    SoloSetting* s = SettingFind(key);
    if (!s) return false;
    const char* v = s->values[s->value];
    return strcmp(v, "on") == 0 || strcmp(v, "1") == 0;
}
static bool SettingIs(const char* key, const char* value) {
    SoloSetting* s = SettingFind(key);
    return s && strcmp(s->values[s->value], value) == 0;
}
static bool SettingSet(SoloSetting* s, const char* value) {
    for (int v = 0; v < s->count; v++) if (_stricmp(s->values[v], value) == 0) { s->value = v; return true; }
    return false;
}

static void SettingsLoad() {
    char path[kPathU8];
    GameDirFile("SAVE\\solo_settings.txt", path, sizeof(path));
    FILE* f = nullptr;
    if ((f = FileOpenU8(path, "rb")) == nullptr) return;
    char line[256];
    while (fgets(line, sizeof(line), f)) {
        char key[64] = {0}, value[64] = {0};
        if (sscanf_s(line, "%63s %63s", key, (unsigned)sizeof(key), value, (unsigned)sizeof(value)) != 2) continue;
        SoloSetting* s = SettingFind(key);
        if (s) SettingSet(s, value);
    }
    fclose(f);
}

static void SettingsSave() {
    char path[kPathU8];
    GameDirFile("SAVE\\solo_settings.txt", path, sizeof(path));
    FILE* f = nullptr;
    if ((f = FileOpenU8(path, "wb")) == nullptr) { Log("settings: save FAILED"); return; }
    for (int i = 0; i < SOLO_SETTING_COUNT; i++) fprintf(f, "%s %s\n", g_settings[i].key, g_settings[i].values[g_settings[i].value]);
    fclose(f);
}

// the shown settings to the scripts (a map of solo play is running)
static bool g_soloActive = false;   // solo play is on: a local splitscreen game on a co-op map (SoloActivate)
static void SettingsPush() {
    if (!g_serverActive || !g_soloActive) return;
    std::string kv;
    for (int i = 0; i < SOLO_SETTING_COUNT; i++) {
        if (!g_settings[i].shown) continue;
        if (!kv.empty()) kv += ' ';
        kv += g_settings[i].key; kv += '='; kv += g_settings[i].values[g_settings[i].value];
    }
    std::string line = "script if (\"SoloSettingsLoaded\" in getroottable()) SoloSettingsLoaded(\"" + kv + "\")\n";
    ServerCommand(line.c_str());
}

// "<key>=<value>" from a list button of the page
static void SettingsCommand(const char* cmd) {
    char key[64] = {0};
    const char* eq = strchr(cmd, '=');
    if (!eq || eq - cmd >= static_cast<int>(sizeof(key))) return;
    memcpy(key, cmd, eq - cmd);
    SoloSetting* s = SettingFind(key);
    if (!s || !s->shown || !SettingSet(s, eq + 1)) { Log("settings: unknown setting command"); return; }
    SettingsSave();
    char m[128]; _snprintf_s(m, sizeof(m), _TRUNCATE, "settings: %s = %s", s->key, s->values[s->value]); Log(m);
    SettingsPush();
    if (_stricmp(s->key, "achievements") == 0) AchCheatsApply();
}

// The default key binds (cfg/solo_binds_default.cfg) go in once, on the first map with this version: from then on the
// keys are the player's, set in Options > Keyboard/Mouse > Edit keys (the "Play Solo" category, scripts/kb_act.lst) and
// kept by the game in config.cfg. host_writeconfig puts them there right away (not only at a clean quit).
// The stop key went from a plain bind (solo_stop) to a held one (+solo_stop: a tap and a hold do different things while
// stacking): whatever key the player has it on (config.cfg) is moved over, so a key they changed stays theirs.
static void SoloMoveStopBind() {
    char path[kPathU8];
    GameDirFile("cfg\\config.cfg", path, sizeof(path));
    FILE* f = nullptr;
    if ((f = FileOpenU8(path, "rb")) == nullptr) { Log("settings: no config.cfg for the stop key"); return; }
    char line[256];
    int moved = 0;
    while (fgets(line, sizeof(line), f)) {
        char key[64] = {0}, cmd[64] = {0};
        // bind "<key>" "<command>" (the first player's; "cmd2 bind" lines are the second's)
        if (sscanf_s(line, "bind \"%63[^\"]\" \"%63[^\"]\"", key, (unsigned)sizeof(key), cmd, (unsigned)sizeof(cmd)) != 2) continue;
        if (_stricmp(cmd, "solo_stop") != 0 || strpbrk(key, "\";")) continue;
        char b[128];
        _snprintf_s(b, sizeof(b), _TRUNCATE, "bind \"%s\" \"+solo_stop\"\n", key);
        ServerCommand(b);
        moved++;
    }
    fclose(f);
    char m[80]; _snprintf_s(m, sizeof(m), _TRUNCATE, "settings: stop key moved to +solo_stop (%d key(s))", moved); Log(m);
}

// A key added to the defaults later goes on its default key only where that key is free for it (config.cfg): unbound,
// or on a "solo_" command the mod no longer has (an old build's) - and only when the player has not bound the command
// to some key already. A key they use for something else stays theirs (the command is then unbound: the key list).
static const char* KeyForBinding(const char* binding);
static void SoloBindNewKey(const char* key, const char* command) {
    if (KeyForBinding(command)) return;
    static const char* const kCurrent[] = { "+solo_stop", "solo_stop", "solo_stack", "+solo_now", "+solo_nowmenu",
                                           "solo_stack_clear", "solo_swap", "+solo_peek", "solo_report" };
    char path[kPathU8];
    GameDirFile("cfg\\config.cfg", path, sizeof(path));
    FILE* f = nullptr;
    bool taken = false;
    if ((f = FileOpenU8(path, "rb")) != nullptr) {
        char line[256];
        while (fgets(line, sizeof(line), f)) {
            char k[64] = {0}, cmd[128] = {0};
            if (sscanf_s(line, "bind \"%63[^\"]\" \"%127[^\"]\"", k, (unsigned)sizeof(k), cmd, (unsigned)sizeof(cmd)) != 2) continue;
            if (_stricmp(k, key) != 0) continue;
            bool stale = _strnicmp(cmd, "solo_", 5) == 0;
            for (const char* c : kCurrent) if (_stricmp(cmd, c) == 0) stale = false;
            if (!stale) taken = true;
        }
        fclose(f);
    }
    char m[128];
    if (taken) {
        _snprintf_s(m, sizeof(m), _TRUNCATE, "settings: %s not bound - the key %s is the player's", command, key); Log(m);
        return;
    }
    _snprintf_s(m, sizeof(m), _TRUNCATE, "bind \"%s\" \"%s\"\n", key, command);
    ServerCommand(m);
}

static void SoloBindsCheck() {
    SoloSetting* s = SettingFind("binds");
    if (!s || s->value == 4) return;
    // a player who had an earlier set gets only what changed since (the rest are theirs now)
    if (s->value == 0) ServerCommand("exec solo_binds_default\n");
    else {
        if (s->value < 2) ServerCommand("bind \"SHIFT\" \"+solo_now\"\n");
        if (s->value < 3) SoloMoveStopBind();
        SoloBindNewKey("g", "+solo_nowmenu");
        SoloBindNewKey("v", "solo_stack_clear");
    }
    ServerCommand("host_writeconfig\n");
    s->value = 4;
    SettingsSave();
    Log("settings: default key binds set (once)");
}

// The page's .res: the frame (named KeyboardMouse, as the dialog is), the key list button, a list button per shown
// setting (current value first), the dialog's own controls hidden.
static const char* kSoloOptionsResHidden = R"RES(
	"DrpMouseYInvert"
	{
		"ControlName"		"BaseModHybridButton"
		"fieldName"			"DrpMouseYInvert"
		"xpos"				"0"
		"ypos"				"0"
		"wide"				"0"
		"tall"				"20"
		"visible"			"0"
		"enabled"			"0"
		"tabPosition"		"0"
		"style"				"DialogListButton"
		"labelText"			"#GameUI_ReverseMouse"
		"list"
		{
			"#L4D360UI_Disabled"	"MouseYInvertDisabled"
			"#L4D360UI_Enabled"		"MouseYInvertEnabled"
		}
	}
	"SldMouseSensitivity"
	{
		"ControlName"			"SliderControl"
		"fieldName"				"SldMouseSensitivity"
		"xpos"					"0"
		"ypos"					"0"
		"wide"					"0"
		"tall"					"20"
		"visible"				"0"
		"enabled"				"0"
		"tabPosition"			"0"
		"minValue"				"1.0f"
		"maxValue"				"20.0f"
		"stepSize"				"1.0"
		"conCommand"			"sensitivity"
		"inverseFill"			"0"
		"BtnDropButton"
		{
			"ControlName"			"BaseModHybridButton"
			"fieldName"				"BtnDropButton"
			"xpos"					"0"
			"ypos"					"0"
			"zpos"					"0"
			"wide"					"0"
			"tall"					"0"
			"autoResize"			"1"
			"pinCorner"				"0"
			"visible"				"0"
			"enabled"				"0"
			"tabPosition"			"0"
			"labelText"				"#GameUI_MouseSensitivity"
			"style"					"LeftDialogButton"
			"command"				""
			"ActivationType"		"1"
			"usablePlayerIndex"		"nobody"
		}
	}
	"DrpRawMouse"
	{
		"ControlName"		"BaseModHybridButton"
		"fieldName"			"DrpRawMouse"
		"xpos"				"0"
		"ypos"				"0"
		"wide"				"0"
		"tall"				"20"
		"visible"			"0"
		"enabled"			"0"
		"tabPosition"		"0"
		"style"				"DialogListButton"
		"labelText"			"#GameUI_RawMouse"
		"list"
		{
			"#L4D360UI_Disabled"	"RawMouseDisabled"
			"#L4D360UI_Enabled"		"RawMouseEnabled"
		}
	}
	"DrpMouseAcceleration"
	{
		"ControlName"		"BaseModHybridButton"
		"fieldName"			"DrpMouseAcceleration"
		"xpos"				"0"
		"ypos"				"0"
		"wide"				"0"
		"tall"				"20"
		"visible"			"0"
		"enabled"			"0"
		"tabPosition"		"0"
		"style"				"DialogListButton"
		"labelText"			"#GameUI_MouseAcceleration"
		"list"
		{
			"#L4D360UI_Disabled"	"MouseAccelerationDisabled"
			"#L4D360UI_Enabled"		"MouseAccelerationEnabled"
		}
	}
	"SldMouseAcceleration"
	{
		"ControlName"			"SliderControl"
		"fieldName"				"SldMouseAcceleration"
		"xpos"					"0"
		"ypos"					"0"
		"wide"					"0"
		"tall"					"20"
		"visible"				"0"
		"enabled"				"0"
		"tabPosition"			"0"
		"minValue"				"1.0f"
		"maxValue"				"1.4f"
		"stepSize"				"0.01"
		"conCommand"			"m_customaccel_exponent"
		"inverseFill"			"0"
		"BtnDropButton"
		{
			"ControlName"			"BaseModHybridButton"
			"fieldName"				"BtnDropButton"
			"xpos"					"0"
			"ypos"					"0"
			"zpos"					"0"
			"wide"					"0"
			"tall"					"0"
			"autoResize"			"1"
			"pinCorner"				"0"
			"visible"				"0"
			"enabled"				"0"
			"tabPosition"			"0"
			"labelText"				"#GameUI_MouseAccelerationAmount"
			"style"					"LeftDialogButton"
			"command"				""
			"ActivationType"		"1"
			"usablePlayerIndex"		"nobody"
		}
	}
	"DrpDeveloperConsole"
	{
		"ControlName"		"BaseModHybridButton"
		"fieldName"			"DrpDeveloperConsole"
		"xpos"				"0"
		"ypos"				"0"
		"wide"				"0"
		"tall"				"20"
		"visible"			"0"
		"enabled"			"0"
		"tabPosition"		"0"
		"style"				"DialogListButton"
		"labelText"			"#L4D360UI_KeyboardOptions_Developer"
		"list"
		{
			"#L4D360UI_Disabled"	"DeveloperConsoleDisabled"
			"#L4D360UI_Enabled"		"DeveloperConsoleEnabled"
		}
	}
)RES";

static bool SoloWriteRes(const char* file, const std::string& r);

static bool SoloOptionsRes() {
    // the controls a player sees, top to bottom: the key list button, then each shown setting
    std::vector<std::string> names;
    names.push_back("BtnEditBindings");
    for (int i = 0; i < SOLO_SETTING_COUNT; i++) if (g_settings[i].shown) names.push_back(std::string("DrpSolo_") + g_settings[i].key);
    names.push_back("BtnSoloReset");   // last: Reset Play Solo (SoloResetAsk)
    const int n = static_cast<int>(names.size());
    std::string r = "\"Resource/UI/BaseModUI/KeyboardMouse.res\"\n{\n";
    char buf[512];
    // the frame's "tall" counts about 50 layout units and grows upward (SoloGuideRes). At least 5: the description on
    // the right runs down to the frame's foot, and 4 (125 units for it) cut the longer Korean ones off
    const int fit = (25 * n + 45 + 49) / 50, frameTall = fit > 5 ? fit : 5;
    _snprintf_s(buf, sizeof(buf), _TRUNCATE,
        "\t\"KeyboardMouse\"\n\t{\n\t\t\"ControlName\"\t\"Frame\"\n\t\t\"fieldName\"\t\"KeyboardMouse\"\n\t\t\"xpos\"\t\"0\"\n"
        "\t\t\"ypos\"\t\"0\"\n\t\t\"wide\"\t\"10\"\n\t\t\"tall\"\t\"%d\"\n\t\t\"autoResize\"\t\"0\"\n\t\t\"visible\"\t\"1\"\n"
        "\t\t\"enabled\"\t\"1\"\n\t\t\"tabPosition\"\t\"0\"\n\t\t\"dialogstyle\"\t\"1\"\n\t}\n", frameTall);
    r += buf;
    int row = 0, shown = 0;
    _snprintf_s(buf, sizeof(buf), _TRUNCATE,
        "\t\"BtnEditBindings\"\n\t{\n\t\t\"ControlName\"\t\"BaseModHybridButton\"\n\t\t\"fieldName\"\t\"BtnEditBindings\"\n"
        "\t\t\"xpos\"\t\"0\"\n\t\t\"ypos\"\t\"25\"\n\t\t\"wide\"\t\"300\"\n\t\t\"tall\"\t\"20\"\n\t\t\"visible\"\t\"1\"\n\t\t\"enabled\"\t\"1\"\n"
        "\t\t\"tabPosition\"\t\"0\"\n\t\t\"wrap\"\t\"1\"\n\t\t\"navUp\"\t\"%s\"\n\t\t\"navDown\"\t\"%s\"\n"
        "\t\t\"labelText\"\t\"#L4D360UI_Controller_Edit_Keys_Buttons\"\n\t\t\"style\"\t\"DefaultButton\"\n"
        "\t\t\"command\"\t\"#L4D360UI_Controller_Edit_Keys_Buttons\"\n\t}\n",
        names[n - 1].c_str(), names[n > 1 ? 1 : 0].c_str());
    r += buf;
    row = 1;
    for (int i = 0; i < SOLO_SETTING_COUNT; i++) {
        const SoloSetting& s = g_settings[i];
        if (!s.shown) continue;
        _snprintf_s(buf, sizeof(buf), _TRUNCATE,
            "\t\"DrpSolo_%s\"\n\t{\n\t\t\"ControlName\"\t\"BaseModHybridButton\"\n\t\t\"fieldName\"\t\"DrpSolo_%s\"\n"
            "\t\t\"xpos\"\t\"0\"\n\t\t\"ypos\"\t\"%d\"\n\t\t\"wide\"\t\"300\"\n\t\t\"tall\"\t\"20\"\n\t\t\"visible\"\t\"1\"\n\t\t\"enabled\"\t\"1\"\n"
            "\t\t\"tabPosition\"\t\"0\"\n\t\t\"navUp\"\t\"%s\"\n\t\t\"navDown\"\t\"%s\"\n\t\t\"labelText\"\t\"%s\"\n"
            "\t\t\"style\"\t\"DialogListButton\"\n\t\t\"list\"\n\t\t{\n",
            s.key, s.key, 25 + 25 * row, names[row - 1].c_str(), names[(row + 1) % n].c_str(), s.label);
        r += buf;
        for (int k = 0; k < s.count; k++) {
            const int v = (s.value + k) % s.count;
            _snprintf_s(buf, sizeof(buf), _TRUNCATE, "\t\t\t\"%s\"\t\"SoloSet:%s=%s\"\n", s.tokens[v], s.key, s.values[v]);
            r += buf;
        }
        r += "\t\t}\n\t}\n";
        row++; shown++;
    }
    _snprintf_s(buf, sizeof(buf), _TRUNCATE,
        "\t\"BtnSoloReset\"\n\t{\n\t\t\"ControlName\"\t\"BaseModHybridButton\"\n\t\t\"fieldName\"\t\"BtnSoloReset\"\n"
        "\t\t\"xpos\"\t\"0\"\n\t\t\"ypos\"\t\"%d\"\n\t\t\"wide\"\t\"300\"\n\t\t\"tall\"\t\"20\"\n\t\t\"visible\"\t\"1\"\n\t\t\"enabled\"\t\"1\"\n"
        "\t\t\"tabPosition\"\t\"0\"\n\t\t\"navUp\"\t\"%s\"\n\t\t\"navDown\"\t\"%s\"\n"
        "\t\t\"labelText\"\t\"#Solo_OptReset\"\n\t\t\"style\"\t\"DefaultButton\"\n\t\t\"command\"\t\"SoloResetAsk\"\n\t}\n",
        25 + 25 * row, names[row - 1].c_str(), names[(row + 1) % n].c_str());
    r += buf;
    // the description on the right, as the advanced video page has it: a title and a text per control, all but the
    // selected one's hidden (SoloOptionsDescribe switches them as the selection moves)
    for (int k = 0; k < n; k++) {
        const char* title = "#L4D360UI_Controller_Edit_Keys_Buttons";
        const char* desc = "#Solo_DescKeys";
        if (k == n - 1) { title = "#Solo_OptReset"; desc = "#Solo_DescReset"; }
        else if (k > 0) {
            int seen = 0;
            for (int i = 0; i < SOLO_SETTING_COUNT; i++) {
                if (!g_settings[i].shown) continue;
                if (++seen == k) { title = g_settings[i].label; desc = g_settings[i].desc; break; }
            }
        }
        _snprintf_s(buf, sizeof(buf), _TRUNCATE,
            "\t\"LblSoloTitle_%s\"\n\t{\n\t\t\"ControlName\"\t\"Label\"\n\t\t\"fieldName\"\t\"LblSoloTitle_%s\"\n"
            "\t\t\"xpos\"\t\"310\"\n\t\t\"ypos\"\t\"25\"\n\t\t\"wide\"\t\"180\"\n\t\t\"tall\"\t\"25\"\n"
            "\t\t\"visible\"\t\"%d\"\n\t\t\"enabled\"\t\"1\"\n\t\t\"tabPosition\"\t\"0\"\n"
            "\t\t\"Font\"\t\"VideoSettingsDescriptionTitle\"\n\t\t\"labelText\"\t\"%s\"\n\t\t\"textAlignment\"\t\"west\"\n"
            "\t\t\"fgcolor_override\"\t\"0 0 0 255\"\n\t\t\"bgcolor_override\"\t\"0 0 0 0\"\n\t\t\"noshortcutsyntax\"\t\"1\"\n\t}\n",
            names[k].c_str(), names[k].c_str(), k == 0 ? 1 : 0, title);
        r += buf;
        _snprintf_s(buf, sizeof(buf), _TRUNCATE,
            "\t\"LblSoloDesc_%s\"\n\t{\n\t\t\"ControlName\"\t\"Label\"\n\t\t\"fieldName\"\t\"LblSoloDesc_%s\"\n"
            "\t\t\"xpos\"\t\"310\"\n\t\t\"ypos\"\t\"60\"\n\t\t\"wide\"\t\"180\"\n\t\t\"tall\"\t\"%d\"\n"
            "\t\t\"visible\"\t\"%d\"\n\t\t\"enabled\"\t\"1\"\n\t\t\"tabPosition\"\t\"0\"\n"
            "\t\t\"Font\"\t\"VideoSettingsDescription\"\n\t\t\"labelText\"\t\"%s\"\n\t\t\"textAlignment\"\t\"north-west\"\n"
            "\t\t\"wrap\"\t\"1\"\n\t\t\"fgcolor_override\"\t\"0 0 0 255\"\n\t\t\"bgcolor_override\"\t\"0 0 0 0\"\n"
            "\t\t\"noshortcutsyntax\"\t\"1\"\n\t}\n",
            names[k].c_str(), names[k].c_str(), frameTall * 50 - 70, k == 0 ? 1 : 0, desc);   // (down to the frame's foot)
        r += buf;
    }
    r += kSoloOptionsResHidden;
    r += "}\n";
    return SoloWriteRes("solo_options.res", r);
}

// ---- the Play Solo pages' .res, from memory ----
// The pages (options, guide, report) are built at run time. They were written as files under update\resource\solo, the
// game's install folder (often not writable, and checked by Steam's file verification); now they stay in memory and
// client.dll's KeyValues::LoadFromFile (SIG_KvLoadFromFile, thiscall: fs, name, pathID, symbol fn; ret 10h) hands
// them over: a name in g_soloRes goes to its own LoadFromBuffer with a CUtlBuffer on the text, as LoadFromFile does
// after reading a file (the calls at +0xE3 CUtlBuffer(grow, size, flags), +0xFC SetExternalBuffer(p, size, put,
// flags 9 = text | read only), +0x114 LoadFromBuffer(name, buf, fs, pathID, fn)). Every other name: the game's own
// code (a trampoline holds the entry's first 6 bytes, "push ebp; mov ebp, esp; sub esp, 40h").
static unsigned char* ExecAlloc(size_t n);
static void ExecSeal(void* p, size_t n);
static bool HudWrite(char* at, const unsigned char* with, size_t n);
struct SoloResText { std::string name; std::vector<char> text; };
static std::vector<SoloResText> g_soloRes;
static unsigned char* g_kvLoadTramp = nullptr;
static char* g_kvBufCtor = nullptr;
static char* g_kvBufExternal = nullptr;
static char* g_kvLoadBuffer = nullptr;
static const SoloResText* SoloResFind(const char* name) {
    for (const SoloResText& r : g_soloRes) {
        const char* a = r.name.c_str();
        const char* b = name;
        for (; *a && *b; a++, b++) {
            const char ca = *a == '\\' ? '/' : (char)tolower((unsigned char)*a);
            const char cb = *b == '\\' ? '/' : (char)tolower((unsigned char)*b);
            if (ca != cb) break;
        }
        if (!*a && !*b) return &r;
    }
    return nullptr;
}
static bool KvLoadMemory(void* kv, void* fs, const char* name, const char* pathID, void* fn, const SoloResText* r) {
    typedef void(__thiscall * CtorFn)(void*, int, int, int);
    typedef void(__thiscall * ExternalFn)(void*, void*, int, int, int);
    typedef bool(__thiscall * LoadFn)(void*, const char*, void*, void*, const char*, void*);
    alignas(8) unsigned char buf[0x40] = {0};   // CUtlBuffer (LoadFromFile keeps it in 0x30 bytes of its frame)
    __try {
        reinterpret_cast<CtorFn>(g_kvBufCtor)(buf, 0, 0, 0);
        reinterpret_cast<ExternalFn>(g_kvBufExternal)(buf, const_cast<char*>(r->text.data()), (int)r->text.size(),
            (int)r->text.size() - 1, 9);
        return reinterpret_cast<LoadFn>(g_kvLoadBuffer)(kv, name, buf, fs, pathID, fn);
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("res: loading from memory faulted"); return false; }
}
static bool __fastcall KvLoadFromFileHook(void* kv, void*, void* fs, const char* name, const char* pathID, void* fn) {
    const SoloResText* r = name ? SoloResFind(name) : nullptr;
    if (r) return KvLoadMemory(kv, fs, name, pathID, fn, r);
    return reinterpret_cast<bool(__thiscall*)(void*, void*, const char*, const char*, void*)>(g_kvLoadTramp)(kv, fs, name, pathID, fn);
}
static bool KvLoadHook() {
    if (g_kvLoadTramp) return true;
    static bool tried = false;
    if (tried) return false;
    tried = true;
    char* at = Sig(SIG_KvLoadFromFile);
    if (!at) return false;
    char* calls[3] = { at + 0xE3, at + 0xFC, at + 0x114 };
    for (char* c : calls) if ((unsigned char)*c != 0xE8) { Log("res: KeyValues::LoadFromFile is not as expected - pages from files"); return false; }
    g_kvBufCtor = RelTarget(calls[0] + 1);
    g_kvBufExternal = RelTarget(calls[1] + 1);
    g_kvLoadBuffer = RelTarget(calls[2] + 1);
    unsigned char* t = ExecAlloc(32);
    if (!t) return false;
    memcpy(t, at, 6);
    t[6] = 0xE9;
    const int back = static_cast<int>((at + 6) - reinterpret_cast<char*>(t + 11));
    memcpy(t + 7, &back, 4);
    ExecSeal(t, 32);
    g_kvLoadTramp = t;
    unsigned char jmp[5] = { 0xE9 };
    const int rel = static_cast<int>(reinterpret_cast<char*>(&KvLoadFromFileHook) - (at + 5));
    memcpy(jmp + 1, &rel, 4);
    if (!HudWrite(at, jmp, 5)) { g_kvLoadTramp = nullptr; return false; }
    Log("res: the Play Solo pages load from memory");
    return true;
}
// <file> as resource/solo/<file>, for the next dialog that loads it
static bool SoloWriteRes(const char* file, const std::string& r) {
    if (!KvLoadHook()) { char m[128]; _snprintf_s(m, sizeof(m), _TRUNCATE, "res: no LoadFromFile hook - resource/solo/%s not loaded", file); Log(m); return false; }
    const std::string name = std::string("resource/solo/") + file;
    SoloResText* slot = nullptr;
    for (SoloResText& e : g_soloRes) if (e.name == name) slot = &e;
    if (!slot) { g_soloRes.push_back(SoloResText{ name, {} }); slot = &g_soloRes.back(); }
    slot->text.assign(r.begin(), r.end());
    slot->text.push_back(0);
    // (older versions wrote it as a file beside the plugin: gone, so nothing stale is ever read instead)
    static bool swept = false;
    if (!swept) {
        swept = true;
        char dll[kPathU8] = {0}, path[kPathU8];
        HMODULE self = nullptr;
        GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
            reinterpret_cast<LPCSTR>(&SoloWriteRes), &self);
        ModuleFileU8(self, dll, sizeof(dll));
        for (int up = 0; up < 2; up++) { char* sl = strrchr(dll, '\\'); if (sl) *sl = 0; }
        static const char* const old[] = { "solo_options.res", "solo_guide.res", "solo_report.res" };
        for (const char* o : old) {
            _snprintf_s(path, sizeof(path), _TRUNCATE, "%s\\resource\\solo\\%s", dll, o);
            if (FileExistsU8(path) && FileDeleteU8(path)) { char m[96]; _snprintf_s(m, sizeof(m), _TRUNCATE, "res: removed the old resource/solo/%s", o); Log(m); }
        }
    }
    return true;
}

// ---- the key list's Use defaults: the mod's keys back ----
// BaseModUI's keybindings dialog fills its defaults in one function (SIG_KeysUseDefaults, thiscall, no args): it runs
// "unbindall" at once, then puts each "bind" of cfg/config_default.cfg (the game's own file, read in client.dll - not
// scripts/kb_def.lst) on the list's rows, and toggleconsole / cancelselect on ` and ESCAPE. The mod's rows (kb_act.lst)
// came out empty and their keys were gone. After it, the mod's default keys (cfg/solo_binds_default.cfg) go on their
// rows the same way the game puts toggleconsole on its own - GetItemForBinding(binding, 0) at +0x1F4,
// AddBinding(item, key) at +0x207 - and are bound now as well (the unbindall already happened).
static unsigned char* g_keysDefTramp = nullptr;
static char* g_keysGetItem = nullptr;
static char* g_keysAddBinding = nullptr;
static const char* const kSoloDefaultKeys[][2] = {
    { "+solo_stop", "b" }, { "solo_stack", "n" }, { "+solo_now", "SHIFT" }, { "+solo_nowmenu", "g" },
    { "solo_stack_clear", "v" }, { "solo_swap", "h" }, { "+solo_peek", "TAB" }, { "solo_report", "F8" },
};
static void KeysDefaultsSolo(void* self) {
    typedef void*(__thiscall * GetItemFn)(void*, const char*, int);
    typedef void(__thiscall * AddBindingFn)(void*, void*, const char*);
    int n = 0;
    for (const auto& k : kSoloDefaultKeys) {
        __try {
            void* item = reinterpret_cast<GetItemFn>(g_keysGetItem)(self, k[0], 0);
            if (item) { reinterpret_cast<AddBindingFn>(g_keysAddBinding)(self, item, k[1]); n++; }
        } __except (EXCEPTION_EXECUTE_HANDLER) { Log("keys: putting a solo key on the list faulted"); return; }
    }
    char m[96]; _snprintf_s(m, sizeof(m), _TRUNCATE, "keys: Use defaults - the solo keys back (%d rows)", n); Log(m);
}
static void __fastcall KeysUseDefaultsHook(void* self, void*) {
    reinterpret_cast<void(__thiscall*)(void*)>(g_keysDefTramp)(self);
    KeysDefaultsSolo(self);
    ServerCommand("exec solo_binds_default\n");
}
static void KeysDefaultsHook() {
    if (g_keysDefTramp) return;
    char* at = Sig(SIG_KeysUseDefaults);
    if (!at) return;
    if ((unsigned char)at[0x1F4] != 0xE8 || (unsigned char)at[0x207] != 0xE8) { Log("keys: Use defaults is not as expected - not hooked"); return; }
    g_keysGetItem = RelTarget(at + 0x1F5);
    g_keysAddBinding = RelTarget(at + 0x208);
    unsigned char* t = ExecAlloc(32);
    if (!t) return;
    memcpy(t, at, 9);   // push ebp; mov ebp, esp; sub esp, 380h
    t[9] = 0xE9;
    const int back = static_cast<int>((at + 9) - reinterpret_cast<char*>(t + 14));
    memcpy(t + 10, &back, 4);
    ExecSeal(t, 32);
    g_keysDefTramp = t;
    unsigned char jmp[5] = { 0xE9 };
    const int rel = static_cast<int>(reinterpret_cast<char*>(&KeysUseDefaultsHook) - (at + 5));
    memcpy(jmp + 1, &rel, 4);
    if (!HudWrite(at, jmp, 5)) { g_keysDefTramp = nullptr; return; }
    Log("keys: Use defaults keeps the solo keys");
}

// ---- the pause menu's Guide (ingamemainmenu_mp.res in pak02_dir.vpk): the same keyboard/mouse dialog on
// resource/solo/solo_guide.res. A topic button per entry on the left (the first is the dialog's BtnEditBindings, the
// control it focuses; its command does nothing here), the selected topic's title and text on the right
// (SoloOptionsDescribe). The texts are tokens (tools/lang.py).
struct SoloGuideTopic { const char* id; const char* title; const char* desc; };
static const SoloGuideTopic g_guide[] = {
    { "ping", "#Solo_GuidePing", "#Solo_GuideDescPing" },
    { "stop", "#Solo_GuideStop", "#Solo_GuideDescStop" },
    { "stack", "#Solo_GuideStack", "#Solo_GuideDescStack" },
    { "swap", "#Solo_GuideSwap", "#Solo_GuideDescSwap" },
    { "badge", "#Solo_GuideBadge", "#Solo_GuideDescBadge" },
    { "workshop", "#Solo_GuideWorkshop", "#Solo_GuideDescWorkshop" },
    { "settings", "#Solo_GuideSettings", "#Solo_GuideDescSettings" },
    { "report", "#Solo_GuideReport", "#Solo_GuideDescReport" },
};
static const int SOLO_GUIDE_COUNT = sizeof(g_guide) / sizeof(g_guide[0]);

static bool SoloGuideRes() {
    const int n = SOLO_GUIDE_COUNT;
    auto name = [](int k) { return k == 0 ? std::string("BtnEditBindings") : std::string("BtnSoloGuide_") + g_guide[k].id; };
    std::string r = "\"Resource/UI/BaseModUI/KeyboardMouse.res\"\n{\n";
    char buf[768];
    // the frame's "tall" counts about 50 layout units (the pause menu: 4 for buttons down to ypos 125); the frame
    // grows upward from a fixed bottom, so a taller one pushes the top off the screen
    const int frameTall = (25 * n + 45 + 49) / 50;
    _snprintf_s(buf, sizeof(buf), _TRUNCATE,
        "\t\"KeyboardMouse\"\n\t{\n\t\t\"ControlName\"\t\"Frame\"\n\t\t\"fieldName\"\t\"KeyboardMouse\"\n\t\t\"xpos\"\t\"0\"\n"
        "\t\t\"ypos\"\t\"0\"\n\t\t\"wide\"\t\"10\"\n\t\t\"tall\"\t\"%d\"\n\t\t\"autoResize\"\t\"0\"\n\t\t\"visible\"\t\"1\"\n"
        "\t\t\"enabled\"\t\"1\"\n\t\t\"tabPosition\"\t\"0\"\n\t\t\"dialogstyle\"\t\"1\"\n\t}\n",
        frameTall);
    r += buf;
    for (int k = 0; k < n; k++) {
        const std::string me = name(k), up = name((k + n - 1) % n), down = name((k + 1) % n);
        _snprintf_s(buf, sizeof(buf), _TRUNCATE,
            "\t\"%s\"\n\t{\n\t\t\"ControlName\"\t\"BaseModHybridButton\"\n\t\t\"fieldName\"\t\"%s\"\n"
            "\t\t\"xpos\"\t\"0\"\n\t\t\"ypos\"\t\"%d\"\n\t\t\"wide\"\t\"170\"\n\t\t\"tall\"\t\"20\"\n\t\t\"visible\"\t\"1\"\n\t\t\"enabled\"\t\"1\"\n"
            "\t\t\"tabPosition\"\t\"0\"\n\t\t\"wrap\"\t\"1\"\n\t\t\"navUp\"\t\"%s\"\n\t\t\"navDown\"\t\"%s\"\n"
            "\t\t\"labelText\"\t\"%s\"\n\t\t\"style\"\t\"DefaultButton\"\n\t\t\"command\"\t\"SoloGuideTopic\"\n\t}\n",
            me.c_str(), me.c_str(), 25 + 25 * k, up.c_str(), down.c_str(), g_guide[k].title);
        r += buf;
        _snprintf_s(buf, sizeof(buf), _TRUNCATE,
            "\t\"LblSoloTitle_%s\"\n\t{\n\t\t\"ControlName\"\t\"Label\"\n\t\t\"fieldName\"\t\"LblSoloTitle_%s\"\n"
            "\t\t\"xpos\"\t\"190\"\n\t\t\"ypos\"\t\"25\"\n\t\t\"wide\"\t\"300\"\n\t\t\"tall\"\t\"25\"\n"
            "\t\t\"visible\"\t\"%d\"\n\t\t\"enabled\"\t\"1\"\n\t\t\"tabPosition\"\t\"0\"\n"
            "\t\t\"Font\"\t\"VideoSettingsDescriptionTitle\"\n\t\t\"labelText\"\t\"%s\"\n\t\t\"textAlignment\"\t\"west\"\n"
            "\t\t\"fgcolor_override\"\t\"0 0 0 255\"\n\t\t\"bgcolor_override\"\t\"0 0 0 0\"\n\t\t\"noshortcutsyntax\"\t\"1\"\n\t}\n",
            me.c_str(), me.c_str(), k == 0 ? 1 : 0, g_guide[k].title);
        r += buf;
        _snprintf_s(buf, sizeof(buf), _TRUNCATE,
            "\t\"LblSoloDesc_%s\"\n\t{\n\t\t\"ControlName\"\t\"Label\"\n\t\t\"fieldName\"\t\"LblSoloDesc_%s\"\n"
            "\t\t\"xpos\"\t\"190\"\n\t\t\"ypos\"\t\"60\"\n\t\t\"wide\"\t\"300\"\n\t\t\"tall\"\t\"%d\"\n"
            "\t\t\"visible\"\t\"%d\"\n\t\t\"enabled\"\t\"1\"\n\t\t\"tabPosition\"\t\"0\"\n"
            "\t\t\"Font\"\t\"VideoSettingsDescription\"\n\t\t\"labelText\"\t\"%s\"\n\t\t\"textAlignment\"\t\"north-west\"\n"
            "\t\t\"wrap\"\t\"1\"\n\t\t\"fgcolor_override\"\t\"0 0 0 255\"\n\t\t\"bgcolor_override\"\t\"0 0 0 0\"\n"
            "\t\t\"noshortcutsyntax\"\t\"1\"\n\t}\n",
            me.c_str(), me.c_str(), frameTall * 50 - 70, k == 0 ? 1 : 0, g_guide[k].desc);   // (down to the frame's foot)
        r += buf;
    }
    r += kSoloOptionsResHidden;
    r += "}\n";
    return SoloWriteRes("solo_guide.res", r);
}

// the title call in the keyboard/mouse dialog's constructor (CBaseModFrame's, thiscall: title + 5 args)
typedef void(__thiscall* FrameTitleFn)(void* self, const char* title, int a, int b, int c, int d, int e);
static FrameTitleFn g_frameTitleOrig = nullptr;
static char* g_kbmTitleCall = nullptr;   // the call's E8
static DWORD g_soloOptsPending = 0;      // the Options button was pressed (tick): the next keyboard/mouse dialog is ours
static int g_soloOptsKind = 0;           // ... as: 0 the settings page, 1 the Guide page (the pause menu's button),
                                         // 2 the bug report window (F8: ReportDialogFrame)
static const char* const kSoloPageRes[] = { "resource/solo/solo_options.res", "resource/solo/solo_guide.res", "resource/solo/solo_report.res" };
static const char* const kSoloPageTitle[] = { "#Solo_OptionsTitle", "#Solo_GuideTitle", "#Solo_ReportTitle" };
static const char* const kSoloPageLog[] = { "options: the keyboard/mouse dialog opens as the Play Solo page",
    "options: the keyboard/mouse dialog opens as the Guide page", "options: the keyboard/mouse dialog opens as the bug report window" };

static void __fastcall HookKbmTitle(char* self, void* /*edx*/, const char* title, int a, int b, int c, int d, int e) {
    if (g_soloOptsPending && GetTickCount() - g_soloOptsPending < 5000) {
        g_soloOptsPending = 0;
        __try {
            char* res = self + 0x22e;
            if (_stricmp(res, "Resource/UI/BaseModUI/KeyboardMouse.res") == 0) {
                const int k = g_soloOptsKind >= 0 && g_soloOptsKind <= 2 ? g_soloOptsKind : 0;
                strcpy_s(res, 64, kSoloPageRes[k]);
                title = kSoloPageTitle[k];
                g_soloPageOpened = true;
                Log(kSoloPageLog[k]);
            } else Log("options: the dialog's .res name is not where expected - left as it is");
        } __except (EXCEPTION_EXECUTE_HANDLER) { Log("options: fault reading the dialog's .res name"); }
    }
    g_frameTitleOrig(self, title, a, b, c, d, e);
}

static void PatchKbmTitle() {
    static bool tried = false;
    if (tried) return;
    tried = true;
    char* str = Sig(SIG_KbmTitleString);
    if (!str) return;
    // push ebx x5; push "#L4D360UI_KeyboardMouse"; mov ecx, esi; call SetTitle
    const unsigned a = static_cast<unsigned>(reinterpret_cast<size_t>(str));
    char pattern[96];
    _snprintf_s(pattern, sizeof(pattern), _TRUNCATE, "53 53 53 53 53 68 %02X %02X %02X %02X 8B CE E8",
        a & 0xFF, (a >> 8) & 0xFF, (a >> 16) & 0xFF, (a >> 24) & 0xFF);
    const SoloSigDef def = { "KbmTitleCall", "client.dll", pattern, 0, SIG_CODE };
    char* at = nullptr;
    const int count = SigScan(def, &at);
    if (count != 1) {
        char m[128]; _snprintf_s(m, sizeof(m), _TRUNCATE, "sig: KbmTitleCall not found in client.dll (%d matches) - no Play Solo page", count); Log(m);
        return;
    }
    char* call = at + 12;
    g_frameTitleOrig = reinterpret_cast<FrameTitleFn>(RelTarget(call + 1));
    DWORD old;
    if (!VirtualProtect(call + 1, 4, PAGE_EXECUTE_READWRITE, &old)) { g_frameTitleOrig = nullptr; return; }
    *reinterpret_cast<int*>(call + 1) = static_cast<int>(reinterpret_cast<char*>(&HookKbmTitle) - (call + 5));
    VirtualProtect(call + 1, 4, old, &old);
    g_kbmTitleCall = call;
    Log("options: keyboard/mouse dialog title hook installed");
}
static void UnpatchKbmTitle() {
    if (!g_kbmTitleCall || !g_frameTitleOrig) return;
    DWORD old;
    if (VirtualProtect(g_kbmTitleCall + 1, 4, PAGE_EXECUTE_READWRITE, &old)) {
        *reinterpret_cast<int*>(g_kbmTitleCall + 1) = static_cast<int>(reinterpret_cast<char*>(g_frameTitleOrig) - (g_kbmTitleCall + 5));
        VirtualProtect(g_kbmTitleCall + 1, 4, old, &old);
    }
    g_kbmTitleCall = nullptr;
}

// The co-op pause menu loads Resource/UI/BaseModUI/InGameMainMenu_MP.res (its constructor: "%s%s.res" with the
// suffix "_MP" when in multiplayer). The game's own copy sits in update/pak01_dir.vpk, which is searched before our
// update/pak02_dir.vpk (filesystem_stdio mounts pak01, pak02, ... of a path in order, each to the tail), so a file of the
// same name in ours would lose. The suffix's "mov eax, offset" is pointed at "_SOLO" instead: the menu reads
// InGameMainMenu_SOLO.res, only in our VPK (the Guide button under Options). Only while solo play is on: an ordinary
// co-op game keeps the game's menu with its partner's picture and name (SoloDeactivate puts "_MP" back).
static char* g_pauseSuffixImm = nullptr;   // the mov's imm32 while patched
static char* g_pauseSuffixSite = nullptr;  // the mov's imm32, once found
static unsigned g_pauseSuffixOrig = 0;
static const char kPauseSuffix[] = "_SOLO";
static void PatchPauseMenuRes() {
    if (g_pauseSuffixImm) return;
    static bool looked = false;
    if (!looked) {
        looked = true;
        char* str = Sig(SIG_PauseMenuMpString);
        if (!str) return;
        // test al, al; mov eax, offset "_MP"; jnz
        const unsigned a = static_cast<unsigned>(reinterpret_cast<size_t>(str));
        char pattern[96];
        _snprintf_s(pattern, sizeof(pattern), _TRUNCATE, "84 C0 B8 %02X %02X %02X %02X 75",
            a & 0xFF, (a >> 8) & 0xFF, (a >> 16) & 0xFF, (a >> 24) & 0xFF);
        const SoloSigDef def = { "PauseMenuSuffix", "client.dll", pattern, 0, SIG_CODE };
        char* at = nullptr;
        const int count = SigScan(def, &at);
        if (count != 1) {
            char m[128]; _snprintf_s(m, sizeof(m), _TRUNCATE, "sig: PauseMenuSuffix not found in client.dll (%d matches) - no Guide button", count); Log(m);
            return;
        }
        g_pauseSuffixSite = at + 3;
    }
    char* imm = g_pauseSuffixSite;
    if (!imm) return;
    DWORD old;
    if (!VirtualProtect(imm, 4, PAGE_EXECUTE_READWRITE, &old)) return;
    g_pauseSuffixOrig = *reinterpret_cast<unsigned*>(imm);
    *reinterpret_cast<unsigned*>(imm) = static_cast<unsigned>(reinterpret_cast<size_t>(kPauseSuffix));
    VirtualProtect(imm, 4, old, &old);
    g_pauseSuffixImm = imm;
    Log("options: pause menu reads InGameMainMenu_SOLO.res");
}
static void UnpatchPauseMenuRes() {
    if (!g_pauseSuffixImm) return;
    DWORD old;
    if (VirtualProtect(g_pauseSuffixImm, 4, PAGE_EXECUTE_READWRITE, &old)) {
        *reinterpret_cast<unsigned*>(g_pauseSuffixImm) = g_pauseSuffixOrig;
        VirtualProtect(g_pauseSuffixImm, 4, old, &old);
    }
    g_pauseSuffixImm = nullptr;
}

// the Options button: the page's file, then the dialog (the command string becomes the dialog's own, in place - the
// button's message is a copy, "SoloOptionsPage" has room for "KeyboardMouse")
static void SoloOptionsOpen(char* cmd) {
    PatchKbmTitle();
    if (!g_kbmTitleCall || !SoloOptionsRes()) return;   // no page: the button does nothing
    g_soloOptsPending = GetTickCount();
    g_soloOptsKind = 0;
    strcpy_s(cmd, strlen("SoloOptionsPage") + 1, "KeyboardMouse");
}

// the pause menu's Guide button: InGameMainMenu::OnCommand opens the keyboard/mouse dialog on "KeyboardMouse" itself
// (checked in client.dll: the compare right after "ReturnToGame"'s, OpenWindow type 0x12 with the menu as parent), so
// closing the page goes back to the pause menu. "SoloGuidePage" is exactly as long as "KeyboardMouse".
static void SoloGuideOpen(char* cmd) {
    PatchKbmTitle();
    if (!g_kbmTitleCall || !SoloGuideRes()) return;
    g_soloOptsPending = GetTickCount();
    g_soloOptsKind = 1;
    strcpy_s(cmd, strlen("SoloGuidePage") + 1, "KeyboardMouse");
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

// ---- portal colour after a character swap: rewrite a portal's m_hFiredByPlayer ----
// A portal shows the team colour of the player who fired it. After an identity swap the firer is the wrong entity.
//   solo_setfirer <portal ent> <new firer ent> <old firer ent>   (sent by the script as a client command)
//   -> script SoloSetFirerDone(<portal ent>, 1|0)
// Entity pointers: edicts are one contiguous array; the command client's edict (entity 1 or 2) gives its address and
// the element size is found by checking which neighbour holds the other player. An entity's handle comes from
// IHandleEntity::GetRefEHandle (vtable slot 2). The field offset: every place in server.dll that points at the name
// "m_hFiredByPlayer" (SendProp / datadesc entries) gives candidate offsets nearby; only one that holds the OLD firer's
// handle in this portal is used (then cached). The edict is flagged FL_EDICT_CHANGED | FL_FULL_EDICT_CHANGED so the
// new value is networked.
static char* g_edictBase = nullptr;   // edict of entity 0
static int g_edictSize = 0;
static int g_firerOff = -1;

static unsigned int EntHandle(void* ent) {
    __try {
        typedef const unsigned int*(__thiscall * Fn)(void*);
        Fn fn = (*reinterpret_cast<Fn**>(ent))[2];
        const unsigned int* h = fn(ent);
        return h ? *h : 0xFFFFFFFF;
    } __except (EXCEPTION_EXECUTE_HANDLER) { return 0xFFFFFFFF; }
}
static void* EdictEnt(char* edict) {
    __try { return *reinterpret_cast<void**>(edict + 12); } __except (EXCEPTION_EXECUTE_HANDLER) { return nullptr; }
}
static bool HandleIs(void* ent, int idx) {
    if (!ent) return false;
    unsigned int h = EntHandle(ent);
    return h != 0xFFFFFFFF && (int)(h & 0x7FF) == idx;
}

// Portal 2 server.dll: the TurnOn input installs StrikeThink as the primary think
// function (+0xC); TurnOff clears it. DT_PortalLaser supplies the two beam endpoints
// and the reflector that spawned a reflected beam.
static void ProbeLasers(const CCommand& args) {
    const int request = atoi(args.argv[1]);
    char line[256];
    char* strikeThink = Sig(SIG_LaserStrikeThink);
    if (g_edictBase) __try {
        if (strikeThink) {
            for (int i = 2; i < args.argc; i++) {
                int idx = atoi(args.argv[i]);
                if (idx <= 0 || idx >= 2048) continue;
                auto* ent = static_cast<char*>(EdictEnt(g_edictBase + idx * g_edictSize));
                if (!HandleIs(ent, idx) || *reinterpret_cast<char**>(ent + 0xC) != strikeThink) continue;
                auto* start = reinterpret_cast<const float*>(ent + 0x768);
                auto* end = reinterpret_cast<const float*>(ent + 0x774);
                unsigned int reflector = *reinterpret_cast<unsigned int*>(ent + 0x764);
                int cube = reflector & 0xFFFF;
                if (cube >= 2048 || EntHandle(EdictEnt(g_edictBase + cube * g_edictSize)) != reflector) cube = -1;
                _snprintf_s(line, sizeof(line), _TRUNCATE,
                    "script if (\"SoloLaserSample\" in getroottable()) SoloLaserSample(%d,%d,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f)\n",
                    request, cube, start[0], start[1], start[2], end[0], end[1], end[2]);
                ServerCommand(line);
            }
        } else Log("laser probe: StrikeThink not found in server.dll");
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("laser probe: fault"); }
    _snprintf_s(line, sizeof(line), _TRUNCATE,
        "script if (\"SoloLaserSampleDone\" in getroottable()) SoloLaserSampleDone(%d)\n", request);
    ServerCommand(line);
}
// learn the edict array from a command client's edict (player entity 1 or 2)
static void LearnEdicts(void* clientEdict) {
    if (g_edictBase || !clientEdict) return;
    char* e = reinterpret_cast<char*>(clientEdict);
    int self = HandleIs(EdictEnt(e), 1) ? 1 : (HandleIs(EdictEnt(e), 2) ? 2 : 0);
    if (!self) return;
    int other = self == 1 ? 2 : 1;
    int sizes[] = { 16, 20, 24, 28, 32 };
    for (int s : sizes) {
        if (HandleIs(EdictEnt(e + (other - self) * s), other)) {
            g_edictSize = s; g_edictBase = e - self * s;
            char m[96]; _snprintf_s(m, sizeof(m), _TRUNCATE, "edicts: element size %d", s); Log(m);
            return;
        }
    }
}
static bool Readable(char* p, char** end) {
    MEMORY_BASIC_INFORMATION mbi;
    if (!VirtualQuery(p, &mbi, sizeof(mbi))) { *end = nullptr; return false; }
    *end = reinterpret_cast<char*>(mbi.BaseAddress) + mbi.RegionSize;
    return mbi.State == MEM_COMMIT && !(mbi.Protect & (PAGE_NOACCESS | PAGE_GUARD));
}
static void FindFirerOffsets(int* out, int* n, int max) {
    *n = 0;
    HMODULE sv = GetModuleHandleA("server.dll");
    if (!sv) return;
    __try {
        IMAGE_DOS_HEADER* dos = reinterpret_cast<IMAGE_DOS_HEADER*>(sv);
        IMAGE_NT_HEADERS* nt = reinterpret_cast<IMAGE_NT_HEADERS*>(reinterpret_cast<char*>(sv) + dos->e_lfanew);
        char* base = reinterpret_cast<char*>(sv);
        char* top = base + nt->OptionalHeader.SizeOfImage;
        const char* name = "m_hFiredByPlayer";
        size_t nl = strlen(name) + 1;
        for (char* p = base; p && p < top; ) {
            char* end = nullptr;
            bool rd = Readable(p, &end);
            if (!end) break;
            if (end > top) end = top;
            if (rd) for (char* q = p; q + nl <= end; q++) {
                if (*q != 'm' || memcmp(q, name, nl) != 0) continue;
                unsigned int target = (unsigned int)(size_t)q;
                for (char* r = base; r && r < top; ) {
                    char* e2 = nullptr;
                    bool rd2 = Readable(r, &e2);
                    if (!e2) break;
                    if (e2 > top) e2 = top;
                    if (rd2) for (char* w = r; w + 0x24 <= e2; w += 4) {
                        if (*reinterpret_cast<unsigned int*>(w) != target) continue;
                        // datadesc: offset right after the name; SendProp: 0x18 / 0x1C after it
                        int cands[] = { 4, 0x18, 0x1C, 0x14, 0x20 };
                        for (int c : cands) {
                            int v = *reinterpret_cast<int*>(w + c);
                            if (v >= 0x40 && v < 0x8000 && (v & 3) == 0 && *n < max) out[(*n)++] = v;
                        }
                    }
                    r = e2;
                }
            }
            p = end;
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("setfirer: scan fault"); }
}
// CProp_Portal::SetFiredByPlayer(CBasePlayer*) of server.dll: assigns the networked handle the proper way (the
// client's outline colour reads its own copy of the firer; a raw write with the edict flagged changed never got
// there). Found by its opening: push ebp; mov ebp,esp; push esi; push edi; mov edi,[ebp+8]; mov esi,ecx; push edi;
// lea ecx,[esi+<firer offset>].
// The portal's edge flames (particle "portal_edge") are coloured on the CLIENT once, when the portal activates
// (client.dll C_Prop_Portal, SIG_ClientEdgeRebuild): the portal's team, overridden by its firer's current team when
// it has a firer, then never again while it stays open. A calibration pedestal gun's portal opens with the other
// player as firer (the players' teams are flipped for the shot), so after a swap the flames kept the other character's
// colour (an extra blue aura on P-body's yellow portal, yellow on Atlas's) though team and firer were mended.
// After a firer change, once the client has the new firer, the edge is rebuilt: EdgeRebuild(this, NULL) stops the old
// particle (this+0x3528) and makes a new one in the current colour. Only for an edge that exists (an open portal).
struct EdgeRefresh { int idx; int firer; int ticks; };   // firer: entity index (client and server handles differ in their serial bits)
static EdgeRefresh g_edgeRefresh[16];
static int g_edgeRefreshN = 0;
static void QueueEdgeRefresh(int idx, int firer) {
    for (int i = 0; i < g_edgeRefreshN; i++) if (g_edgeRefresh[i].idx == idx) { g_edgeRefresh[i].firer = firer; g_edgeRefresh[i].ticks = 6; return; }
    if (g_edgeRefreshN < 16) g_edgeRefresh[g_edgeRefreshN++] = { idx, firer, 6 };
}
static void* ClientEnt(int idx) {
    static void* list = nullptr;
    if (!list) {
        HMODULE cl = GetModuleHandleA("client.dll");
        CreateInterfaceFn ci = cl ? (CreateInterfaceFn)GetProcAddress(cl, "CreateInterface") : nullptr;
        list = ci ? ci("VClientEntityList003", nullptr) : nullptr;
        if (!list) return nullptr;
    }
    typedef void*(__thiscall * GetEnt)(void*, int);
    return (*reinterpret_cast<GetEnt**>(list))[3](list, idx);
}
static void EdgeRefreshFrame() {
    if (!g_edgeRefreshN) return;
    static int build = -1;   // the client's edge function looked for once: 1 found, 0 not
    static char* rebuild = nullptr;
    if (build < 0) {
        rebuild = Sig(SIG_ClientEdgeRebuild);   // (its pattern holds the edge particle's offset, +0x3528)
        build = rebuild ? 1 : 0;
        if (!build) Log("portal edge: client.dll edge function not found, edge colour not refreshed");
    }
    for (int i = g_edgeRefreshN - 1; i >= 0; i--) {
        EdgeRefresh& r = g_edgeRefresh[i];
        if (--r.ticks > 0) continue;
        bool done = true;
        if (build == 1) __try {
            char* e = static_cast<char*>(ClientEnt(r.idx));
            // wait (up to 10 s) until the client has the new firer and the edge exists: a portal without its partner
            // has no edge yet, it is made when the pair links (with whatever firer the client has then)
            unsigned int cf = e ? *reinterpret_cast<unsigned int*>(e + 0x351c) : 0xFFFFFFFF;
            bool ready = e && cf != 0xFFFFFFFF && (int)(cf & 0xFFF) == r.firer && *reinterpret_cast<void**>(e + 0x3528);
            if (!ready && r.ticks > -600) done = false;
            else if (ready) {
                typedef void(__thiscall * EdgeFn)(void*, void*);
                reinterpret_cast<EdgeFn>(rebuild)(e, nullptr);
                char m[64]; _snprintf_s(m, sizeof(m), _TRUNCATE, "portal edge %d: recoloured", r.idx); Log(m);
            } else {
                char m[96]; _snprintf_s(m, sizeof(m), _TRUNCATE, "portal edge %d: not refreshed (client firer 0x%X, edge %d)", r.idx,
                    cf, e && *reinterpret_cast<void**>(e + 0x3528) ? 1 : 0); Log(m);
            }
        } __except (EXCEPTION_EXECUTE_HANDLER) { Log("portal edge: fault"); }
        if (done) g_edgeRefresh[i] = g_edgeRefresh[--g_edgeRefreshN];
    }
}

typedef void(__thiscall* SetFiredByFn)(void* portal, void* player);
static SetFiredByFn g_setFiredBy = nullptr;
static bool g_setFiredBySearched = false;
static SetFiredByFn FindSetFiredBy(int off) {
    HMODULE sv = GetModuleHandleA("server.dll");
    if (!sv) return nullptr;
    unsigned char sig[17] = { 0x55, 0x8B, 0xEC, 0x56, 0x57, 0x8B, 0x7D, 0x08, 0x8B, 0xF1, 0x57, 0x8D, 0x8E, 0, 0, 0, 0 };
    memcpy(sig + 13, &off, 4);
    SetFiredByFn found = nullptr;
    int count = 0;
    __try {
        IMAGE_DOS_HEADER* dos = reinterpret_cast<IMAGE_DOS_HEADER*>(sv);
        IMAGE_NT_HEADERS* nt = reinterpret_cast<IMAGE_NT_HEADERS*>(reinterpret_cast<char*>(sv) + dos->e_lfanew);
        IMAGE_SECTION_HEADER* s = IMAGE_FIRST_SECTION(nt);
        for (int i = 0; i < nt->FileHeader.NumberOfSections; i++, s++) {
            if (!(s->Characteristics & IMAGE_SCN_MEM_EXECUTE)) continue;
            unsigned char* p = reinterpret_cast<unsigned char*>(sv) + s->VirtualAddress;
            unsigned char* end = p + s->Misc.VirtualSize - sizeof(sig);
            for (; p < end; p++)
                if (p[0] == 0x55 && memcmp(p, sig, sizeof(sig)) == 0) { found = reinterpret_cast<SetFiredByFn>(p); count++; }
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("setfirer: setter scan fault"); return nullptr; }
    char m[96]; _snprintf_s(m, sizeof(m), _TRUNCATE, "setfirer: SetFiredByPlayer matches %d", count); Log(m);
    return count == 1 ? found : nullptr;
}
static bool SetFirer(int portalIdx, int newIdx, int oldIdx) {
    if (!g_edictBase) { Log("setfirer: edicts unknown"); return false; }
    if (portalIdx <= 0 || portalIdx >= 2048 || newIdx < 1 || newIdx > 2 || oldIdx < 0 || oldIdx > 2) { Log("setfirer: bad indices"); return false; }
    char* pe = g_edictBase + portalIdx * g_edictSize;
    void* portal = EdictEnt(pe);
    // oldIdx 0: "whichever player it is now, or none" (the portal's own firer may not be what the script believes)
    bool anyOld = oldIdx == 0;
    if (oldIdx == 0) oldIdx = newIdx == 1 ? 2 : 1;
    void* newP = EdictEnt(g_edictBase + newIdx * g_edictSize);
    void* oldP = EdictEnt(g_edictBase + oldIdx * g_edictSize);
    if (!HandleIs(portal, portalIdx) || !HandleIs(newP, newIdx) || !HandleIs(oldP, oldIdx)) { Log("setfirer: bad entities"); return false; }
    unsigned int hNew = EntHandle(newP), hOld = EntHandle(oldP);
    __try {
        if (g_firerOff < 0) {
            int c[64], n = 0;
            FindFirerOffsets(c, &n, 64);
            for (int i = 0; i < n && g_firerOff < 0; i++) {
                unsigned int v = *reinterpret_cast<unsigned int*>(reinterpret_cast<char*>(portal) + c[i]);                if (v == hOld || v == hNew) g_firerOff = c[i];
            }
            // a portal nobody fired yet (a calibration pedestal gun's) holds an empty handle: take the one candidate
            // that is empty, when "whoever it is now, or none" was asked (else the offset was never learned on that map)
            if (g_firerOff < 0 && anyOld) {
                int empty = -1, nEmpty = 0;
                for (int i = 0; i < n; i++) {
                    if (*reinterpret_cast<unsigned int*>(reinterpret_cast<char*>(portal) + c[i]) != 0xFFFFFFFF) continue;
                    if (empty != c[i]) { empty = c[i]; nEmpty++; }
                }
                if (nEmpty == 1) g_firerOff = empty;
            }
            char m[128]; _snprintf_s(m, sizeof(m), _TRUNCATE, "setfirer: %d candidate offsets, m_hFiredByPlayer at 0x%X", n, g_firerOff); Log(m);
            if (g_firerOff < 0) return false;
        }
        unsigned int* f = reinterpret_cast<unsigned int*>(reinterpret_cast<char*>(portal) + g_firerOff);
        if (*f != hOld && *f != hNew && !(anyOld && *f == 0xFFFFFFFF)) { Log("setfirer: field does not hold the old firer"); return false; }
        bool changed = *f != hNew;
        if (changed) { char m[96]; _snprintf_s(m, sizeof(m), _TRUNCATE, "setfirer: portal %d firer %d -> %d", portalIdx, oldIdx, newIdx); Log(m); }
        if (!g_setFiredBySearched) { g_setFiredBySearched = true; g_setFiredBy = FindSetFiredBy(g_firerOff); }
        if (g_setFiredBy) {
            if (*f == hNew) *f = 0xFFFFFFFF;   // a raw write earlier left the client behind: assign it again for real
            g_setFiredBy(portal, newP);
        }
        if (*f != hNew) {
            *f = hNew;
            *reinterpret_cast<int*>(pe) |= (1 << 0) | (1 << 8);   // FL_EDICT_CHANGED | FL_FULL_EDICT_CHANGED
        }
        if (changed) QueueEdgeRefresh(portalIdx, newIdx);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("setfirer: fault"); return false; }
}

// ---- carried cube hand-over on a character swap ----
//   solo_handover <request> <cube> <to> <from> [<cube> <to> <from>]   (sent by the script as a client command)
//   -> script SoloHandoverDone(<request>, 1|0)
// A cube belongs to the character, so on a swap it must move from one player entity to the other. Letting go with
// "+use" is predicted by the client, the new pickup is not: each slot's held-object clone (view-model grab) then
// showed the old cube or nothing for a few ticks. This does it the way the game moves a held object through a portal:
// with m_bSilentDropAndPickup set, ForceDropOfCarriedPhysObjects(NULL) on every old holder, then PickupObject(cube,
// false) on every new holder - all in one server call, so the clients get one consistent state.
// Portal 2 server.dll (slots checked below): CPortal_Player vtable slot 0x6E8 = PickupObject(CBaseEntity*, bool)
// (opens "can't pick up what you stand on", CanPickupObject, PlayerPickupObject, TLK_PLAYER_PICKED_UP_ITEM), slot 0x6EC
// = ForceDropOfCarriedPhysObjects(CBaseEntity*) (queues a "ForceDropPhysObjects" input inside a physics callback, else
// drops with m_bForcingDrop, +0x1364, set around it). m_bSilentDropAndPickup is +0x13A8 (datadesc), set by the game's
// own re-grab through a portal (0x10382FD0); here only around the pickup (see below).
// both players' vtables hold PickupObject / ForceDropOfCarriedPhysObjects in the slots used below
static bool PlayerSlotsKnown(void* const* players) {
    char* pickup = Sig(SIG_PortalPlayerPickup);
    char* drop = Sig(SIG_PortalPlayerForceDrop);
    if (!pickup || !drop) return false;
    __try {
        for (int i = 0; i < 2; i++) {
            void** vt = *reinterpret_cast<void** const*>(players[i]);
            if (vt[0x6E8 / 4] != pickup || vt[0x6EC / 4] != drop) return false;
        }
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
}
static bool Handover(const CCommand& args) {
    if (!g_edictBase) { Log("handover: edicts unknown"); return false; }
    const int pairs = (args.argc - 2) / 3;
    if (pairs < 1 || pairs > 2) return false;
    void* cube[2] = {}; void* to[2] = {}; void* from[2] = {};
    for (int i = 0; i < pairs; i++) {
        int c = atoi(args.argv[2 + i * 3]), t = atoi(args.argv[3 + i * 3]), f = atoi(args.argv[4 + i * 3]);
        if (c <= 2 || c >= 2048 || (t != 1 && t != 2) || (f != 1 && f != 2) || t == f) { Log("handover: bad arguments"); return false; }
        cube[i] = EdictEnt(g_edictBase + c * g_edictSize);
        to[i] = EdictEnt(g_edictBase + t * g_edictSize);
        from[i] = EdictEnt(g_edictBase + f * g_edictSize);
        if (!HandleIs(cube[i], c) || !HandleIs(to[i], t) || !HandleIs(from[i], f)) { Log("handover: bad entities"); return false; }
    }
    typedef void(__thiscall * PickupFn)(void*, void*, bool);
    typedef void(__thiscall * DropFn)(void*, void*);
    // m_bSilentDropAndPickup only around the PICKUP: there it skips just the cube's OnPhysGunPickup and the
    // "physgun_pickup" event (the pickup sound). On the drop it would also skip resetting the old holder's portal gun
    // (CPlayerPickupController shutdown, 0x103CA05C): that gun kept its holding glow and hum on the other character
    // (user 2026-12-01) - the game sets it there only because the same player picks the object right back up.
    void* players[2] = { EdictEnt(g_edictBase + 1 * g_edictSize), EdictEnt(g_edictBase + 2 * g_edictSize) };
    if (!HandleIs(players[0], 1) || !HandleIs(players[1], 2)) { Log("handover: bad players"); return false; }
    if (!PlayerSlotsKnown(players)) { Log("handover: player pickup / drop functions not where expected"); return false; }
    bool ok = true;
    __try {
        // every old holder lets go first: a player already carrying something does not pick up another
        for (int i = 0; i < pairs; i++) {
            if (i == 1 && from[1] == from[0]) continue;
            DropFn drop = reinterpret_cast<DropFn>((*reinterpret_cast<void***>(from[i]))[0x6EC / 4]);
            drop(from[i], nullptr);
        }
        for (int i = 0; i < pairs; i++) {
            PickupFn pickup = reinterpret_cast<PickupFn>((*reinterpret_cast<void***>(to[i]))[0x6E8 / 4]);
            reinterpret_cast<char*>(to[i])[0x13A8] = 1;
            pickup(to[i], cube[i], false);
            reinterpret_cast<char*>(to[i])[0x13A8] = 0;
        }
        // The carrying hum: CPortal_Player's think (0x10363300) starts the looping "PortalPlayer.ObjectUse" while the
        // player holds something (+0x1374) and keeps its sound guid at +0x1568; with nothing held it stops that guid
        // (its stop stack plays object_use_stop). The holdings just swapped, so swap the guids too: the hum running
        // goes on unbroken instead of a fresh start on the new holder and a stop on the old one (user 2026-12-01:
        // a sound on every swap). Its source stays the old entity, which now stands where the other one was - and in
        // split screen that slot's listener is right there too.
        int* g1 = reinterpret_cast<int*>(reinterpret_cast<char*>(players[0]) + 0x1568);
        int* g2 = reinterpret_cast<int*>(reinterpret_cast<char*>(players[1]) + 0x1568);
        int g = *g1; *g1 = *g2; *g2 = g;
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("handover: fault"); ok = false; }
    __try { for (void* p : players) reinterpret_cast<char*>(p)[0x13A8] = 0; } __except (EXCEPTION_EXECUTE_HANDLER) {}
    if (!ok) return false;
    char m[96]; _snprintf_s(m, sizeof(m), _TRUNCATE, "handover: %d cube(s) moved", pairs); Log(m);
    return true;
}

// ---- portal shot line through the engine (IEngineTrace "EngineTraceServer004" of engine.dll) ----
// The script's TraceLine stops at railings and fences that portal shots pass, and can't tell what it hit. TraceRay
// with the portal-shot mask answers both: where a shot would stop, and that surface's flags (no-portal) / contents.
// Checked in engine.dll (CEngineTraceServer vtable): 0 GetPointContents, 1 GetPointContents_WorldOnly (2 args),
// 3 ClipRayToEntity, 4 ClipRayToCollideable (4 args each), 5 TraceRay (the big one). Ray_t is the CS:GO-style one:
// four VectorAligned, then a world-axis-transform pointer at 0x40 and the bools at 0x44 (the trace code tests
// [ray+0x44]). trace_t (CGameTrace): endpos 12, plane normal 24, fraction 44, contents 48, startsolid 55,
// surface.name 60, surface.flags 66, hit entity 76.
//   solo_shottrace <skip entity> sx sy sz ex ey ez [mask [id]] -> script SoloShotTraceDone(ok, frac, x, y, z, nx, ny, nz,
//   contents, flags, "surface"[, id]). Mask 0 (or none): the portal-shot mask. The id keeps traces asked in one frame
//   apart (solo/bot.nut SoloShotAsk).
static void* g_enginetrace = nullptr;
static void* g_modelInfo = nullptr;
static void* g_memAlloc = nullptr;
struct alignas(16) SoloRay {
    float start[4]; float delta[4]; float startOffset[4]; float extents[4];
    const void* worldAxisTransform; bool isRay; bool isSwept; char pad[10];
};
static_assert(offsetof(SoloRay, isRay) == 0x44, "Ray_t layout");
class SoloSkipFilter {   // ITraceFilter: ShouldHitEntity(IHandleEntity*, int mask), GetTraceType()
public:
    virtual bool ShouldHitEntity(void* ent, int) {
        if (ent == skip || ent == partner || ent == held) return false;
        for (int i = 0; i < bridgeCount; ++i) if (ent == bridges[i]) return false;
        return true;
    }
    virtual int GetTraceType() { return worldOnly ? 1 : 0; }

    bool SkipBridge(void* ent) {
        if (!ent || bridgeCount == ARRAYSIZE(bridges) || !ShouldHitEntity(ent, 0)) return false;
        bridges[bridgeCount++] = ent;
        return true;
    }

    void* skip = nullptr;
    void* partner = nullptr;
    void* held = nullptr;   // the cube the human carries (solo_heldskip): it floats on the ping ray
    bool worldOnly = false;
private:
    void* bridges[16];
    int bridgeCount = 0;
};
// Portal 2's MASK_SHOT_PORTAL: CONTENTS_SOLID | CONTENTS_WINDOW | CONTENTS_MOVEABLE | CONTENTS_MONSTER (grates - railings,
// fences - are not in it)
static const unsigned int SOLO_MASK_SHOT_PORTAL = 0x1 | 0x2 | 0x4000 | 0x2000000;
// The cube the human carries, kept by the script (use.nut SoloHumanHeldTick: solo_heldskip <ent|0>). It floats right in
// front of the eyes, so a move ping's floor trace met its top first and the bot was sent onto the cube.
static int g_heldSkipIdx = 0;
static void* HeldSkipEnt() {
    if (!g_edictBase || g_heldSkipIdx <= 2 || g_heldSkipIdx >= 2048) return nullptr;
    void* ent = EdictEnt(g_edictBase + g_heldSkipIdx * g_edictSize);
    return HandleIs(ent, g_heldSkipIdx) ? ent : nullptr;
}
static bool TracePortalRay(int skipIdx, const float* a, const float* b, unsigned int mask, bool portalShot, char* tr) {
    if (!g_enginetrace) return false;
    SoloRay ray = {};
    for (int i = 0; i < 3; i++) { ray.start[i] = a[i]; ray.delta[i] = b[i] - a[i]; }
    ray.isRay = true;
    ray.isSwept = (ray.delta[0] != 0 || ray.delta[1] != 0 || ray.delta[2] != 0);
    SoloSkipFilter filter;
    if (g_edictBase && skipIdx > 0 && skipIdx < 2048) filter.skip = EdictEnt(g_edictBase + skipIdx * g_edictSize);
    if (g_edictBase && portalShot && (skipIdx == 1 || skipIdx == 2)) {
        filter.partner = EdictEnt(g_edictBase + (3 - skipIdx) * g_edictSize);
    }
    if (!portalShot && skipIdx == 1) {   // the human's move ping floor check: not on the cube held, nor on the bot
        filter.held = HeldSkipEnt();
        if (g_edictBase) filter.partner = EdictEnt(g_edictBase + 2 * g_edictSize);
    }
    memset(tr, 0, 256);
    __try {
        typedef void(__thiscall * TraceRayFn)(void*, const SoloRay&, unsigned int, void*, void*);
        auto traceRay = reinterpret_cast<TraceRayFn>((*reinterpret_cast<void***>(g_enginetrace))[5]);
        // Trace the same segment again so nearby walls or glass still block the shot.
        for (;;) {
            traceRay(g_enginetrace, ray, mask, &filter, tr);
            if (!portalShot) break;
            const char* surface = *reinterpret_cast<const char* const*>(tr + 60);
            if (!surface || strcmp(surface, "hard_light_bridge") != 0) break;
            if (!filter.SkipBridge(*reinterpret_cast<void* const*>(tr + 76))) break;
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("shottrace: fault"); return false; }
    return true;
}
static bool ShotTrace(int skipIdx, const float* a, const float* b, unsigned int mask, bool portalShot, char* out, size_t outLen) {
    alignas(16) char tr[256] = {};
    if (!TracePortalRay(skipIdx, a, b, mask, portalShot, tr)) return false;
    const float* endpos = reinterpret_cast<const float*>(tr + 12);
    const float* normal = reinterpret_cast<const float*>(tr + 24);
    float frac = *reinterpret_cast<const float*>(tr + 44);
    int contents = *reinterpret_cast<const int*>(tr + 48);
    const char* name = nullptr;
    unsigned short flags = *reinterpret_cast<const unsigned short*>(tr + 66);
    __try { name = *reinterpret_cast<const char* const*>(tr + 60); if (name) { volatile char c = name[0]; (void)c; } } __except (EXCEPTION_EXECUTE_HANDLER) { name = nullptr; }
    char sname[96] = "";
    if (name) for (int i = 0; i < 95 && name[i]; i++) sname[i] = (name[i] == '"' || name[i] == '\\') ? '/' : name[i];
    _snprintf_s(out, outLen, _TRUNCATE, "%.4f, %.1f, %.1f, %.1f, %.3f, %.3f, %.3f, %d, %d, \"%s\"",
                frac, endpos[0], endpos[1], endpos[2], normal[0], normal[1], normal[2], contents, (int)flags, sname);
    return true;
}

// Find a portal-passable opening in the wall between the human's eye and ping target using SOLO_MASK_SHOT_PORTAL.
// VScript's TraceLine uses MASK_NPCWORLDSTATIC and hits CONTENTS_MONSTERCLIP clips placed across glass walls
// (e.g. mp_coop_paint_crazy_box's octagonal window hole), hiding the real opening completely.
static bool HoleFind(int skipIdx, const float* eye, const float* pos, const float* hit, const float* nIn,
                     float* outBest, float* outN, int* outCells, float* outC) {
    if (!g_enginetrace) return false;
    auto dot3 = [](const float* u, const float* v) { return u[0] * v[0] + u[1] * v[1] + u[2] * v[2]; };
    auto len3 = [&](const float* u) { return sqrtf(dot3(u, u)); };
    float v[3] = { pos[0] - eye[0], pos[1] - eye[1], pos[2] - eye[2] };
    float dist = len3(v);
    if (dist < 96.0f) return false;
    float d[3] = { v[0] / dist, v[1] / dist, v[2] / dist };

    alignas(16) char tr[256] = {};
    if (!TracePortalRay(skipIdx, eye, pos, SOLO_MASK_SHOT_PORTAL, true, tr)) return false;
    float frac = *reinterpret_cast<const float*>(tr + 44);
    const float* trPos = reinterpret_cast<const float*>(tr + 12);
    const float* trN = reinterpret_cast<const float*>(tr + 24);

    float C[3] = {}, N[3] = {};
    float nLen = len3(nIn), dn = dot3(nIn, d);
    float trDist = frac * dist;
    if (frac < 1.0f && trDist > 24.0f && trDist < dist - 32.0f) {
        for (int k = 0; k < 3; k++) C[k] = trPos[k];
        float hc[3] = { hit[0] - C[0], hit[1] - C[1], hit[2] - C[2] };
        if (nLen > 0.5f && fabsf(dn) > 0.3f && fabsf(dot3(nIn, hc)) < 16.0f) {
            for (int k = 0; k < 3; k++) N[k] = nIn[k];
        } else {
            for (int k = 0; k < 3; k++) N[k] = trN[k];
        }
    } else {
        if (nLen > 0.5f && fabsf(dn) > 0.3f) {
            float he[3] = { hit[0] - eye[0], hit[1] - eye[1], hit[2] - eye[2] };
            float s = dot3(nIn, he) / dn;
            for (int k = 0; k < 3; k++) { C[k] = eye[k] + d[k] * s; N[k] = nIn[k]; }
        } else {
            float he[3] = { hit[0] - eye[0], hit[1] - eye[1], hit[2] - eye[2] };
            float s = dot3(d, he);
            for (int k = 0; k < 3; k++) C[k] = eye[k] + d[k] * s;
            float fl = sqrtf(d[0] * d[0] + d[1] * d[1]);
            if (fl > 0.001f) { N[0] = d[0] / fl; N[1] = d[1] / fl; N[2] = 0.0f; }
        }
    }
    float NL = len3(N);
    if (NL < 0.5f) return false;
    for (int k = 0; k < 3; k++) N[k] /= NL;
    float ec[3] = { eye[0] - C[0], eye[1] - C[1], eye[2] - C[2] };
    if (dot3(N, ec) < 0.0f) for (int k = 0; k < 3; k++) N[k] = -N[k];
    if (fabsf(N[0]) > 0.97f) { N[0] = N[0] > 0 ? 1.0f : -1.0f; N[1] = 0; N[2] = 0; }
    else if (fabsf(N[1]) > 0.97f) { N[0] = 0; N[1] = N[1] > 0 ? 1.0f : -1.0f; N[2] = 0; }
    else if (fabsf(N[2]) > 0.97f) { N[0] = 0; N[1] = 0; N[2] = N[2] > 0 ? 1.0f : -1.0f; }

    for (int k = 0; k < 3; k++) { outC[k] = C[k]; outN[k] = N[k]; }

    // a = norm(cross(N, (0, 0, 1))), b = norm(cross(a, N))
    float a[3] = { N[1], -N[0], 0.0f };
    float aL = len3(a);
    if (aL < 0.5f) { a[0] = 1.0f; a[1] = 0.0f; a[2] = 0.0f; }
    else { a[0] /= aL; a[1] /= aL; a[2] /= aL; }
    float b[3] = {
        a[1] * N[2] - a[2] * N[1],
        a[2] * N[0] - a[0] * N[2],
        a[0] * N[1] - a[1] * N[0]
    };
    float bL = len3(b);
    if (bL < 0.5f) return false;
    for (int k = 0; k < 3; k++) b[k] /= bL;

    static const int K = 24;
    static const int W = 2 * K + 1;   // 49x49 = 2401 cells (+/-192u at 8u step)
    static const float STEP = 8.0f;
    bool open[W][W];
    bool seen[W][W] = {};
    for (int i = 0; i < W; i++) {
        float oi = (i - K) * STEP;
        for (int j = 0; j < W; j++) {
            float oj = (j - K) * STEP;
            float p[3] = {
                C[0] + a[0] * oi + b[0] * oj,
                C[1] + a[1] * oi + b[1] * oj,
                C[2] + a[2] * oi + b[2] * oj
            };
            float s0[3] = { p[0] + N[0] * 24.0f, p[1] + N[1] * 24.0f, p[2] + N[2] * 24.0f };
            float s1[3] = { p[0] - N[0] * 24.0f, p[1] - N[1] * 24.0f, p[2] - N[2] * 24.0f };
            if (!TracePortalRay(skipIdx, s0, s1, SOLO_MASK_SHOT_PORTAL, true, tr)) return false;
            float f = *reinterpret_cast<const float*>(tr + 44);
            bool startSolid = tr[55] != 0;
            open[i][j] = (!startSolid && f >= 1.0f);
        }
    }

    int stackX[W * W], stackY[W * W];
    bool found = false;
    float bestD = 0.0f;
    int bestCells = 0;
    float bestPos[3] = {};
    static const int off[4][2] = { {1, 0}, {-1, 0}, {0, 1}, {0, -1} };
    for (int i = 0; i < W; i++) {
        for (int j = 0; j < W; j++) {
            if (!open[i][j] || seen[i][j]) continue;
            int sp = 0;
            stackX[sp] = i; stackY[sp] = j; sp++;
            seen[i][j] = true;
            bool edge = false;
            int count = 0;
            float si = 0.0f, sj = 0.0f, nearD = 1e9f;
            while (sp > 0) {
                sp--;
                int cx = stackX[sp], cy = stackY[sp];
                count++;
                si += (float)cx; sj += (float)cy;
                float dd = (float)((cx - K) * (cx - K) + (cy - K) * (cy - K));
                if (dd < nearD) nearD = dd;
                if (cx == 0 || cy == 0 || cx == W - 1 || cy == W - 1) edge = true;
                for (int o = 0; o < 4; o++) {
                    int nx = cx + off[o][0], ny = cy + off[o][1];
                    if (nx < 0 || ny < 0 || nx >= W || ny >= W || seen[nx][ny] || !open[nx][ny]) continue;
                    seen[nx][ny] = true;
                    stackX[sp] = nx; stackY[sp] = ny; sp++;
                }
            }
            if (edge || count < 6) continue;
            if (!found || nearD < bestD) {
                found = true;
                bestD = nearD;
                bestCells = count;
                float mi = (si / (float)count - K) * STEP;
                float mj = (sj / (float)count - K) * STEP;
                for (int k = 0; k < 3; k++) bestPos[k] = C[k] + a[k] * mi + b[k] * mj;
            }
        }
    }
    if (!found) {
        char msg[160];
        _snprintf_s(msg, sizeof(msg), _TRUNCATE, "holefind: no hole at (%.1f %.1f %.1f) n=(%.1f %.1f %.1f) - grid:", C[0], C[1], C[2], N[0], N[1], N[2]);
        Log(msg);
        for (int j = W - 1; j >= 0; j -= 2) {
            char row[W / 2 + 8];
            row[0] = ' '; row[1] = ' ';
            int ri = 2;
            for (int i = 0; i < W; i += 2) row[ri++] = open[i][j] ? '.' : '#';
            row[ri] = '\0';
            Log(row);
        }
        *outCells = 0;
        return false;
    }
    for (int k = 0; k < 3; k++) outBest[k] = bestPos[k];
    *outCells = bestCells;
    return true;
}

// Fizzlers that are on right now (world boxes), sent by the script before a spot search (solo_fizzlers). A portal shot
// does not get past one, and walking through one fizzles the walker's portals - neither shows in a trace (triggers).
struct FizzBox { float mins[3], maxs[3]; };
static std::vector<FizzBox> g_fizzlers;
static bool g_fizzWalk = false;   // the bot has a portal open that crossing a fizzler would take away

// does segment a-b pass through the box grown by `grow` (negative: shrunk)?
static bool SegHitsBox(const float* a, const float* b, const FizzBox& bx, float grow) {
    float t0 = 0.0f, t1 = 1.0f;
    for (int i = 0; i < 3; i++) {
        float lo = bx.mins[i] - grow, hi = bx.maxs[i] + grow, d = b[i] - a[i];
        if (fabsf(d) < 0.0001f) {
            if (a[i] <= lo || a[i] >= hi) return false;
            continue;
        }
        float u = (lo - a[i]) / d, v = (hi - a[i]) / d;
        if (u > v) { float s = u; u = v; v = s; }
        if (u > t0) t0 = u;
        if (v < t1) t1 = v;
        if (t0 > t1) return false;
    }
    return true;
}
static bool SegHitsFizzler(const float* a, const float* b, float grow) {
    for (const auto& bx : g_fizzlers) if (SegHitsBox(a, b, bx, grow)) return true;
    return false;
}

static bool ShotLineClear(int skipIdx, const float* eye, const float* aimAt) {
    if (SegHitsFizzler(eye, aimAt, -0.5f)) return false;   // the shot fizzles in the field
    alignas(16) char tr[256] = {};
    if (!TracePortalRay(skipIdx, eye, aimAt, SOLO_MASK_SHOT_PORTAL, true, tr)) return false;
    unsigned short flags = *reinterpret_cast<const unsigned short*>(tr + 66);
    int contents = *reinterpret_cast<const int*>(tr + 48);
    if ((flags & 0x20) != 0 || (contents & 0x2) != 0) return false;   // SURF_NOPORTAL, CONTENTS_WINDOW
    float frac = *reinterpret_cast<const float*>(tr + 44);
    if (frac >= 0.999f) return true;
    const float* hit = reinterpret_cast<const float*>(tr + 12);
    float dx = hit[0] - aimAt[0], dy = hit[1] - aimAt[1], dz = hit[2] - aimAt[2];
    return dx * dx + dy * dy + dz * dz <= 24.0f * 24.0f;
}

// Does a portal shot from the eye land on the target surface itself (the script's SoloShotLands)? Traced on 32u past
// the target point, it must stop right there: near the point, in the target's plane, on a face turned the same way.
// A line only up to a point 1.5u off the face was "clear" while the real shot slid past the face (mp_coop_laser_2).
static bool ShotLands(int skipIdx, const float* eye, const float* target, const float* n) {
    float d[3] = { target[0] - eye[0], target[1] - eye[1], target[2] - eye[2] };
    float l = sqrtf(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
    if (l < 1.0f) return false;
    float past[3] = { target[0] + d[0] / l * 32.0f, target[1] + d[1] / l * 32.0f, target[2] + d[2] / l * 32.0f };
    if (SegHitsFizzler(eye, target, -0.5f)) return false;
    alignas(16) char tr[256] = {};
    if (!TracePortalRay(skipIdx, eye, past, SOLO_MASK_SHOT_PORTAL, true, tr)) return false;
    unsigned short flags = *reinterpret_cast<const unsigned short*>(tr + 66);
    int contents = *reinterpret_cast<const int*>(tr + 48);
    if ((flags & 0x20) != 0 || (contents & 0x2) != 0) return false;   // SURF_NOPORTAL, CONTENTS_WINDOW
    if (*reinterpret_cast<const float*>(tr + 44) >= 0.999f) return false;   // met nothing there
    const float* hit = reinterpret_cast<const float*>(tr + 12);
    const float* hn = reinterpret_cast<const float*>(tr + 24);
    float h[3] = { hit[0] - target[0], hit[1] - target[1], hit[2] - target[2] };
    if (h[0] * h[0] + h[1] * h[1] + h[2] * h[2] > 24.0f * 24.0f) return false;
    if (fabsf(h[0] * n[0] + h[1] * n[1] + h[2] * n[2]) > 4.0f) return false;
    return hn[0] * n[0] + hn[1] * n[1] + hn[2] * n[2] >= 0.9f;
}

static bool ThroughAimCalc(const float* pingPos, const float* pingN, const float* eye, const float* h, float slack, float* outAim) {
    float wx = h[0] - eye[0], wy = h[1] - eye[1], wz = h[2] - eye[2];
    float den = pingN[0] * wx + pingN[1] * wy + pingN[2] * wz;
    if (fabsf(den) < 0.0001f) return false;
    float s = (pingN[0] * (pingPos[0] - eye[0]) + pingN[1] * (pingPos[1] - eye[1]) + pingN[2] * (pingPos[2] - eye[2])) / den;
    if (s < 1.05f) return false;
    float ax = eye[0] + wx * s, ay = eye[1] + wy * s, az = eye[2] + wz * s;
    float dx = ax - pingPos[0], dy = ay - pingPos[1], dz = az - pingPos[2];
    if (dx * dx + dy * dy + dz * dz > slack * slack) return false;
    outAim[0] = ax; outAim[1] = ay; outAim[2] = az;
    return true;
}

static const unsigned int SOLO_MASK_FIRE_FLOOR = 0x1u | 0x2u | 0x8u | 0x4000u | 0x10000u;

static bool FireTraceFloorRay(int botIdx, const float* a, const float* b, char* tr) {
    if (!g_enginetrace) return false;
    SoloRay ray = {};
    for (int i = 0; i < 3; i++) { ray.start[i] = a[i]; ray.delta[i] = b[i] - a[i]; }
    ray.isRay = true;
    ray.isSwept = (ray.delta[0] != 0 || ray.delta[1] != 0 || ray.delta[2] != 0);
    SoloSkipFilter filter;
    if (g_edictBase && botIdx > 0 && botIdx < 2048) filter.skip = EdictEnt(g_edictBase + botIdx * g_edictSize);
    if (g_edictBase && (botIdx == 1 || botIdx == 2)) filter.partner = EdictEnt(g_edictBase + (3 - botIdx) * g_edictSize);
    filter.held = HeldSkipEnt();
    memset(tr, 0, 256);
    __try {
        typedef void(__thiscall * TraceRayFn)(void*, const SoloRay&, unsigned int, void*, void*);
        auto traceRay = reinterpret_cast<TraceRayFn>((*reinterpret_cast<void***>(g_enginetrace))[5]);
        traceRay(g_enginetrace, ray, SOLO_MASK_FIRE_FLOOR, &filter, tr);
    } __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
    return true;
}

static bool FireFindFloor(int botIdx, float x, float y, float zTop, float zBot, float fallbackTop, float* outF) {
    alignas(16) char tr[256] = {};
    float a[3] = { x, y, zTop }, b[3] = { x, y, zBot };
    if (!FireTraceFloorRay(botIdx, a, b, tr)) return false;
    if (tr[55] != 0 && fallbackTop < zTop - 4.0f && fallbackTop > zBot + 4.0f) {
        a[2] = fallbackTop;
        if (!FireTraceFloorRay(botIdx, a, b, tr)) return false;
    }
    if (tr[55] != 0) return false;
    float frac = *reinterpret_cast<const float*>(tr + 44);
    if (frac >= 1.0f || frac <= 0.0005f) return false;
    const float* normal = reinterpret_cast<const float*>(tr + 24);
    if (normal[2] < 0.65f) return false;
    const float* endpos = reinterpret_cast<const float*>(tr + 12);
    float f[3] = { endpos[0], endpos[1], endpos[2] };
    float u0[3] = { f[0], f[1], f[2] + 2.0f }, u1[3] = { f[0], f[1], f[2] + 68.0f };
    if (!FireTraceFloorRay(botIdx, u0, u1, tr)) return false;
    if (tr[55] != 0 || *reinterpret_cast<const float*>(tr + 44) < 1.0f) return false;
    outF[0] = f[0]; outF[1] = f[1]; outF[2] = f[2];
    return true;
}

struct FireSpotCand {
    float pos[3];
    float walk[3];
    float aim[3];
    float cost;
    bool hasWalk;
};

static inline float FlatDist2(const float* a, const float* b) {
    float dx = a[0] - b[0], dy = a[1] - b[1];
    return dx * dx + dy * dy;
}
static inline float Dist3(const float* a, const float* b) {
    float dx = a[0] - b[0], dy = a[1] - b[1], dz = a[2] - b[2];
    return sqrtf(dx * dx + dy * dy + dz * dz);
}

// A spot whose straight way from the bot runs through a fizzler, while the bot has a portal to lose: tried last (the
// script checks the real path before walking it)
static float FizzWalkPenalty(const float* from, const float* F) {
    if (!g_fizzWalk || g_fizzlers.empty()) return 0.0f;
    float a[3] = { from[0], from[1], from[2] + 36.0f }, b[3] = { F[0], F[1], F[2] + 36.0f };
    return SegHitsFizzler(a, b, 16.0f) ? 4000.0f : 0.0f;
}

static void FindFireSpotsThrough(
    int botIdx, const float* from, float eyeH, const float* humanOrg, const float* humanEye,
    const float* pingPos, const float* pingN, const float* holePos, const float* throughN, float slack,
    bool hasAway, const float* awayPos, std::vector<FireSpotCand>& outSpots, int* outChecked)
{
    static const float PI_F = 3.14159265358979323846f;
    float hf[3] = {};
    bool hasHf = FireFindFloor(botIdx, humanEye[0], humanEye[1], humanEye[2], humanEye[2] - 200.0f, humanEye[2] - 1.0f, hf);
    struct Pt2 { float x, y; };
    std::vector<Pt2> cs;
    cs.reserve(256);
    const float* bases[2] = { hasHf ? hf : nullptr, from };
    static const float radii[6] = { 24.0f, 48.0f, 72.0f, 96.0f, 128.0f, 160.0f };
    for (int bi = 0; bi < 2; bi++) {
        if (!bases[bi]) continue;
        for (float r : radii) {
            for (int i = 0; i < 12; i++) {
                float a = i * (PI_F / 6.0f);
                cs.push_back({ bases[bi][0] + cosf(a) * r, bases[bi][1] + sinf(a) * r });
            }
        }
    }
    float fl = sqrtf(throughN[0] * throughN[0] + throughN[1] * throughN[1]);
    if (fl > 0.5f) {
        float fx = throughN[0] / fl, fy = throughN[1] / fl;
        float sx = -fy, sy = fx;
        static const float lats[5] = { 0.0f, 40.0f, -40.0f, 96.0f, -96.0f };
        for (float k = 32.0f; k <= 480.0f; k += 32.0f) {
            for (float l : lats) {
                cs.push_back({ holePos[0] + fx * k + sx * l, holePos[1] + fy * k + sy * l });
            }
        }
    }

    std::vector<FireSpotCand> cands;
    cands.reserve(cs.size());
    for (const auto& c : cs) {
        float F[3] = {};
        if (!FireFindFloor(botIdx, c.x, c.y, from[2] + 200.0f, from[2] - 200.0f, from[2] + 64.0f, F)) continue;
        float fhDot = (F[0] - holePos[0]) * throughN[0] + (F[1] - holePos[1]) * throughN[1] + (F[2] - holePos[2]) * throughN[2];
        if (fhDot < 16.0f) continue;   // stay on the human's side of the wall
        if (FlatDist2(F, humanOrg) < 40.0f * 40.0f) continue;
        if (hasAway && FlatDist2(F, awayPos) < 12.0f * 12.0f) continue;
        bool dup = false;
        for (const auto& o : cands) {
            if (FlatDist2(o.pos, F) < 16.0f * 16.0f && fabsf(o.pos[2] - F[2]) < 16.0f) { dup = true; break; }
        }
        if (dup) continue;
        float eye[3] = { F[0], F[1], F[2] + eyeH }, a[3] = {};
        if (!ThroughAimCalc(pingPos, pingN, eye, holePos, slack, a)) continue;
        FireSpotCand cd = {};
        for (int k = 0; k < 3; k++) {
            cd.pos[k] = F[k];
            cd.aim[k] = a[k] + pingN[k] * 1.5f;
        }
        cd.cost = Dist3(F, from) + fabsf(F[2] - from[2]) + 2.0f * Dist3(a, pingPos) + FizzWalkPenalty(from, F);
        cd.hasWalk = false;
        cands.push_back(cd);
    }
    std::sort(cands.begin(), cands.end(), [](const FireSpotCand& x, const FireSpotCand& y) { return x.cost < y.cost; });

    int checked = 0;
    int limit = (int)cands.size() < 64 ? (int)cands.size() : 64;
    for (int i = 0; i < limit && (int)outSpots.size() < 12; i++) {
        float eye[3] = { cands[i].pos[0], cands[i].pos[1], cands[i].pos[2] + eyeH };
        checked++;
        float tgt[3] = { cands[i].aim[0] - pingN[0] * 1.5f, cands[i].aim[1] - pingN[1] * 1.5f, cands[i].aim[2] - pingN[2] * 1.5f };
        if (ShotLands(botIdx, eye, tgt, pingN)) outSpots.push_back(cands[i]);
    }
    *outChecked = checked;
}

static void FindFireSpotsPlain(
    int botIdx, const float* from, float eyeH, const float* humanOrg,
    const float* aimAt, const float* aimN, bool hasAway, const float* awayPos,
    std::vector<FireSpotCand>& outSpots, int* outChecked)
{
    static const float PI_F = 3.14159265358979323846f;
    struct Pt2 { float x, y; };
    std::vector<Pt2> cs;
    cs.reserve(256);
    static const float aimR[8] = { 64.0f, 128.0f, 192.0f, 256.0f, 352.0f, 448.0f, 576.0f, 700.0f };
    for (float r : aimR) {
        for (int i = 0; i < 16; i++) {
            float a = i * (PI_F / 8.0f);
            cs.push_back({ aimAt[0] + cosf(a) * r, aimAt[1] + sinf(a) * r });
        }
    }
    static const float fromR[4] = { 48.0f, 96.0f, 160.0f, 240.0f };
    for (float r : fromR) {
        for (int i = 0; i < 16; i++) {
            float a = i * (PI_F / 8.0f);
            cs.push_back({ from[0] + cosf(a) * r, from[1] + sinf(a) * r });
        }
    }
    float dx = aimAt[0] - from[0], dy = aimAt[1] - from[1];
    float dl = sqrtf(dx * dx + dy * dy);
    if (dl > 1.0f) {
        float ux = dx / dl, uy = dy / dl;
        for (float s = 32.0f; s < dl && s <= 700.0f; s += 32.0f) {
            cs.push_back({ from[0] + ux * s, from[1] + uy * s });
        }
    }

    std::vector<FireSpotCand> cands;
    cands.reserve(cs.size() + 16);
    for (const auto& c : cs) {
        float F[3] = {};
        if (!FireFindFloor(botIdx, c.x, c.y, from[2] + 200.0f, from[2] - 200.0f, from[2] + 64.0f, F)) continue;
        if (hasAway && FlatDist2(F, awayPos) < 64.0f * 64.0f) continue;
        if (FlatDist2(F, humanOrg) < 36.0f * 36.0f && fabsf(F[2] - humanOrg[2]) < 64.0f) continue;
        bool dup = false;
        for (const auto& o : cands) {
            if (FlatDist2(o.pos, F) < 16.0f * 16.0f && fabsf(o.pos[2] - F[2]) < 16.0f) { dup = true; break; }
        }
        if (dup) continue;
        FireSpotCand cd = {};
        for (int k = 0; k < 3; k++) { cd.pos[k] = F[k]; cd.aim[k] = aimAt[k]; }
        cd.cost = Dist3(F, from) + fabsf(F[2] - from[2]) + FizzWalkPenalty(from, F);
        cd.hasWalk = false;
        cands.push_back(cd);
    }

    // Ledge-edge spots when shooting far down below a walkway (SoloFireLedgeSpots)
    if (from[2] >= aimAt[2] + 64.0f) {
        static const float LEDGE_OVERHANG = 8.0f;
        auto floorAbove = [&](float px, float py, float* out) {
            float F[3] = {};
            if (!FireFindFloor(botIdx, px, py, from[2] + 200.0f, from[2] - 200.0f, from[2] + 64.0f, F)) return false;
            if (F[2] <= aimAt[2] + 64.0f) return false;
            out[0] = F[0]; out[1] = F[1]; out[2] = F[2];
            return true;
        };
        for (int i = 0; i < 16; i++) {
            float a = i * (PI_F / 8.0f), dirx = cosf(a), diry = sinf(a);
            float miss = 0.0f, hs = 0.0f, hit[3] = {};
            bool hasHit = false;
            for (float s = 16.0f; s <= 320.0f; s += 16.0f) {
                if (floorAbove(aimAt[0] + dirx * s, aimAt[1] + diry * s, hit)) { hasHit = true; hs = s; break; }
                miss = s;
            }
            if (!hasHit || miss == 0.0f) continue;
            for (int k = 0; k < 3; k++) {
                float mid = (miss + hs) * 0.5f, F[3] = {};
                if (floorAbove(aimAt[0] + dirx * mid, aimAt[1] + diry * mid, F) && fabsf(F[2] - hit[2]) < 8.0f) {
                    hit[0] = F[0]; hit[1] = F[1]; hit[2] = F[2]; hs = mid;
                } else {
                    miss = mid;
                }
            }
            float over[3] = { hit[0] - dirx * LEDGE_OVERHANG, hit[1] - diry * LEDGE_OVERHANG, hit[2] };
            if (hasAway && FlatDist2(over, awayPos) < 64.0f * 64.0f) continue;
            if (FlatDist2(over, humanOrg) < 36.0f * 36.0f && fabsf(over[2] - humanOrg[2]) < 64.0f) continue;
            alignas(16) char tr[256] = {};
            float p0[3] = { hit[0], hit[1], hit[2] + 36.0f }, p1[3] = { over[0], over[1], over[2] + 36.0f };
            if (!FireTraceFloorRay(botIdx, p0, p1, tr)) continue;
            if (tr[55] != 0 || *reinterpret_cast<const float*>(tr + 44) < 1.0f) continue;
            FireSpotCand cd = {};
            for (int k = 0; k < 3; k++) { cd.pos[k] = over[k]; cd.walk[k] = hit[k]; cd.aim[k] = aimAt[k]; }
            cd.cost = Dist3(hit, from) + fabsf(hit[2] - from[2]) + FizzWalkPenalty(from, hit);
            cd.hasWalk = true;
            cands.push_back(cd);
        }
    }

    std::sort(cands.begin(), cands.end(), [](const FireSpotCand& x, const FireSpotCand& y) { return x.cost < y.cost; });

    int checked = 0;
    int limit = (int)cands.size() < 80 ? (int)cands.size() : 80;
    for (int i = 0; i < limit && (int)outSpots.size() < 12; i++) {
        float eye[3] = { cands[i].pos[0], cands[i].pos[1], cands[i].pos[2] + eyeH };
        checked++;
        bool ok;
        if (aimN) {
            float tgt[3] = { cands[i].aim[0] - aimN[0] * 1.5f, cands[i].aim[1] - aimN[1] * 1.5f, cands[i].aim[2] - aimN[2] * 1.5f };
            ok = ShotLands(botIdx, eye, tgt, aimN);
        } else {
            ok = ShotLineClear(botIdx, eye, cands[i].aim);   // (an older script sends no normal)
        }
        if (ok) outSpots.push_back(cands[i]);
    }
    *outChecked = checked;
}

static void HandleFireSpotsCmd(const CCommand& args) {
    int reqId = atoi(args.argv[1]);
    int mode = atoi(args.argv[2]);
    int botIdx = atoi(args.argv[3]);
    float from[3] = { (float)atof(args.argv[4]), (float)atof(args.argv[5]), (float)atof(args.argv[6]) };
    float eyeH = (float)atof(args.argv[7]);
    float humanOrg[3] = { (float)atof(args.argv[8]), (float)atof(args.argv[9]), (float)atof(args.argv[10]) };
    std::vector<FireSpotCand> spots;
    int checked = 0, outMode = mode;
    if (mode == 1 && args.argc >= 31) {
        float humanEye[3] = { (float)atof(args.argv[11]), (float)atof(args.argv[12]), (float)atof(args.argv[13]) };
        float pingPos[3] = { (float)atof(args.argv[14]), (float)atof(args.argv[15]), (float)atof(args.argv[16]) };
        float pingN[3] = { (float)atof(args.argv[17]), (float)atof(args.argv[18]), (float)atof(args.argv[19]) };
        float holePos[3] = { (float)atof(args.argv[20]), (float)atof(args.argv[21]), (float)atof(args.argv[22]) };
        float throughN[3] = { (float)atof(args.argv[23]), (float)atof(args.argv[24]), (float)atof(args.argv[25]) };
        float slack = (float)atof(args.argv[26]);
        bool hasAway = atoi(args.argv[27]) != 0;
        float away[3] = { (float)atof(args.argv[28]), (float)atof(args.argv[29]), (float)atof(args.argv[30]) };
        FindFireSpotsThrough(botIdx, from, eyeH, humanOrg, humanEye, pingPos, pingN, holePos, throughN, slack, hasAway, away, spots, &checked);
        if (spots.empty()) {
            // Fall back to plain direct spots in the same frame when no spot shoots through the opening
            float aimAt[3] = { pingPos[0] + pingN[0] * 1.5f, pingPos[1] + pingN[1] * 1.5f, pingPos[2] + pingN[2] * 1.5f };
            int checked2 = 0;
            FindFireSpotsPlain(botIdx, from, eyeH, humanOrg, aimAt, pingN, hasAway, away, spots, &checked2);
            checked += checked2;
            outMode = 0;
        }
    } else if (mode == 0 && args.argc >= 18) {
        float aimAt[3] = { (float)atof(args.argv[11]), (float)atof(args.argv[12]), (float)atof(args.argv[13]) };
        bool hasAway = atoi(args.argv[14]) != 0;
        float away[3] = { (float)atof(args.argv[15]), (float)atof(args.argv[16]), (float)atof(args.argv[17]) };
        float aimN[3] = {};
        bool hasN = args.argc >= 21;
        if (hasN) for (int k = 0; k < 3; k++) aimN[k] = (float)atof(args.argv[18 + k]);
        FindFireSpotsPlain(botIdx, from, eyeH, humanOrg, aimAt, hasN ? aimN : nullptr, hasAway, away, spots, &checked);
    }
    char line[2048];
    int pos = _snprintf_s(line, sizeof(line), _TRUNCATE,
        "script if (\"SoloFireSpotsDone\" in getroottable()) SoloFireSpotsDone(%d,%d,%d,[", reqId, outMode, checked);
    for (size_t i = 0; i < spots.size() && pos > 0 && pos < (int)sizeof(line) - 80; i++) {
        const auto& s = spots[i];
        // each spot into a buffer of its own first: one that does not fit is left out whole (a cut one, or _TRUNCATE's
        // -1 added to pos, would break the script line)
        char one[200];
        const int n = s.hasWalk
            ? _snprintf_s(one, sizeof(one), _TRUNCATE, "%s[%.1f,%.1f,%.1f,%.1f,%.1f,%.1f]", i > 0 ? "," : "", s.pos[0], s.pos[1], s.pos[2], s.walk[0], s.walk[1], s.walk[2])
            : _snprintf_s(one, sizeof(one), _TRUNCATE, "%s[%.1f,%.1f,%.1f]", i > 0 ? "," : "", s.pos[0], s.pos[1], s.pos[2]);
        if (n <= 0 || pos + n >= (int)sizeof(line) - 4) break;
        memcpy(line + pos, one, (size_t)n + 1);
        pos += n;
    }
    if (pos > 0 && pos < (int)sizeof(line) - 4) {
        _snprintf_s(line + pos, sizeof(line) - pos, _TRUNCATE, "])\n");
    }
    ServerCommand(line);
}

// IVEngineServer slots 129/131: HasPaintmap and SphereTracePaintSurface.
// The probe uses the world brush model and reads paint power IDs from a CUtlVector<unsigned char>.
struct PaintPowers {
    unsigned char* data;
    int allocated, growSize, size;
    unsigned char* elements;
};
static_assert(offsetof(PaintPowers, size) == 12, "CUtlVector layout");

static unsigned int GelOnBridge(const float* pos, const float* axis) {
    SoloRay ray = {};
    for (int i = 0; i < 3; ++i) {
        ray.start[i] = pos[i] + axis[i] * 5.0f;
        ray.delta[i] = -axis[i] * 10.0f;
    }
    ray.isRay = ray.isSwept = true;
    SoloSkipFilter filter;
    if (g_edictBase) {
        filter.skip = EdictEnt(g_edictBase + g_edictSize);
        filter.partner = EdictEnt(g_edictBase + 2 * g_edictSize);
    }
    alignas(16) char trace[256] = {};
    using TraceRayFn = void(__thiscall*)(void*, const SoloRay&, unsigned int, void*, void*);
    auto traceRay = reinterpret_cast<TraceRayFn>((*reinterpret_cast<void***>(g_enginetrace))[5]);
    traceRay(g_enginetrace, ray, SOLO_MASK_SHOT_PORTAL, &filter, trace);
    const char* surface = *reinterpret_cast<const char* const*>(trace + 60);
    const float* end = reinterpret_cast<const float*>(trace + 12);
    const float* normal = reinterpret_cast<const float*>(trace + 24);
    auto* wall = *reinterpret_cast<char* const*>(trace + 76);
    const float facing = normal[0] * axis[0] + normal[1] * axis[1] + normal[2] * axis[2];
    const float offset = (end[0] - pos[0]) * axis[0] + (end[1] - pos[1]) * axis[1] + (end[2] - pos[2]) * axis[2];
    if (trace[55] || !wall || !surface || strcmp(surface, "hard_light_bridge") != 0 ||
        facing < 0.65f || fabsf(offset) > 4.0f) return 0;

    // CProjectedWallEntity's IPaintableEntity subobject exposes the paint power at a point.
    // Verify the server layout and method before calling it on the ray's hit entity.
    const char* wallVt = SigAbs(SIG_BridgeWallVt);
    const char* paintableVt = SigAbs(SIG_BridgePaintableVt);
    const char* pointPower = Sig(SIG_BridgePaintPower);
    if (!wallVt || !paintableVt || !pointPower || *reinterpret_cast<const char* const*>(wall) != wallVt) return 0;
    auto* paintable = wall + 0x3bc;
    const auto* vtable = *reinterpret_cast<const char* const* const*>(paintable);
    if (reinterpret_cast<const char*>(vtable) != paintableVt || vtable[1] != pointPower ||
        memcmp(vtable[1], "\x55\x8b\xec\x8b\x45\x08\xf3\x0f\x10\x00", 10) != 0 ||
        *reinterpret_cast<const int*>(paintable + 0x3c) <= 0 ||
        !*reinterpret_cast<const void* const*>(paintable + 0x48)) return 0;
    using PointPowerFn = int(__thiscall*)(void*, const float*);
    const int power = reinterpret_cast<PointPowerFn>(const_cast<char*>(vtable[1]))(paintable, end);
    return power == 0 ? 1 : power == 2 ? 2 : 0;
}

static unsigned int GelOnWorld(const void* world, const float* pos, const float* axis, PaintPowers& powers) {
    SoloRay ray = {};
    for (int i = 0; i < 3; ++i) {
        ray.start[i] = pos[i] + axis[i] * 5.0f;
        ray.delta[i] = -axis[i] * 10.0f;
    }
    ray.isRay = ray.isSwept = true;
    SoloSkipFilter filter;
    filter.worldOnly = true;
    alignas(16) char trace[256] = {};
    using TraceRayFn = void(__thiscall*)(void*, const SoloRay&, unsigned int, void*, void*);
    auto traceRay = reinterpret_cast<TraceRayFn>((*reinterpret_cast<void***>(g_enginetrace))[5]);
    traceRay(g_enginetrace, ray, 0x1, &filter, trace); // CONTENTS_SOLID
    const float* normal = reinterpret_cast<const float*>(trace + 24);
    const float* hit = reinterpret_cast<const float*>(trace + 12);
    const float facing = normal[0] * axis[0] + normal[1] * axis[1] + normal[2] * axis[2];
    const float offset = (hit[0] - pos[0]) * axis[0] + (hit[1] - pos[1]) * axis[1] + (hit[2] - pos[2]) * axis[2];
    if (trace[55] || facing < 0.4f || fabsf(offset) > 2.0f) return 0;

    // The paint trace compares surface normals with a 0.9 dot threshold. World up misses the stock ramps.
    using TracePaintFn = void(__thiscall*)(void*, const void*, const float*, const float*, float, PaintPowers*);
    auto tracePaint = reinterpret_cast<TracePaintFn>((*reinterpret_cast<void***>(g_engine))[131]);
    powers.size = 0;
    tracePaint(g_engine, world, hit, normal, 8.0f, &powers);
    unsigned int gel = 0;
    for (int i = 0; i < powers.size; ++i) {
        if (powers.data[i] == 0) gel |= 1; // BOUNCE_POWER
        if (powers.data[i] == 2) gel |= 2; // SPEED_POWER
    }
    return gel;
}

// solo_gel_probe <batch> x y z [...] -> two bits per point, for bounce and speed paint.
// solo_wall_gel_probe also takes a signed axis at each point for the side facing the player.
static unsigned int ProbeGel(const CCommand& args, int count, bool wall) {
    if (!g_modelInfo || !g_engine || !g_memAlloc || !g_enginetrace) return 0;
    PaintPowers powers = {};
    unsigned int mask = 0;
    __try {
        using HasPaintmapFn = bool(__thiscall*)(void*);
        auto hasPaintmap = reinterpret_cast<HasPaintmapFn>((*reinterpret_cast<void***>(g_engine))[129]);
        using GetModelFn = const void*(__thiscall*)(void*, int);
        auto getModel = reinterpret_cast<GetModelFn>((*reinterpret_cast<void***>(g_modelInfo))[1]);
        const void* world = hasPaintmap(g_engine) ? getModel(g_modelInfo, 1) : nullptr;
        const int stride = wall ? 4 : 3;
        for (int i = 0; i < count; ++i) {
            const int j = 2 + i * stride;
            const float pos[] = { (float)atof(args.argv[j]), (float)atof(args.argv[j + 1]), (float)atof(args.argv[j + 2]) };
            if (!_finite(pos[0]) || !_finite(pos[1]) || !_finite(pos[2])) continue;
            float axis[] = { 0.0f, 0.0f, 1.0f };
            if (wall) {
                const int direction = atoi(args.argv[j + 3]); // +/-1: X, +/-2: Y
                if (direction == 0 || direction < -2 || direction > 2) continue;
                axis[2] = 0.0f;
                axis[abs(direction) - 1] = direction > 0 ? 1.0f : -1.0f;
            }
            unsigned int gel = world ? GelOnWorld(world, pos, axis, powers) : 0;
            if (!gel) gel = GelOnBridge(pos, axis);
            mask |= gel << (i * 2);
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("gel probe: fault"); mask = 0; }
    if (powers.data) {
        using FreeFn = void(__thiscall*)(void*, void*);
        auto freeMemory = reinterpret_cast<FreeFn>((*reinterpret_cast<void***>(g_memAlloc))[5]);
        freeMemory(g_memAlloc, powers.data);
    }
    return mask;
}

#include "solo_path.h"

// ---- swap counter on the game's own challenge-mode HUD (CHUDChallengeStats: lower right, black 0 0 0 180 box) ----
// The element only draws on challenge maps and shows the co-op game rules' portal count (+0x70). Two patches in
// client.dll (found by signature; nothing is written when one is missing):
//   IsChallengeMap (SIG_IsChallengeMap)  -> mov al, [g_hudShow]; ret
//   OnThink count  (SIG_HudCountRules)   mov eax, [g_pGameRules] -> mov eax, [g_fakeRulesPtr]   (count = g_fakeRules[0x70/4])
// The portals label gets its text here ("스왑:"). The .res (mod/vpk/resource/ui/hud_challenge_stats_panel.res, also
// read by single-player challenge mode) defaults to the stock box; CounterVisible switches it to the co-op one.
//   solo_hud <show 0|1> <swaps> <gold> <silver> <bronze>   (gold -1: no targets) -> script SoloHudDone(1|0)
static unsigned char g_hudShow = 0;
static int g_fakeRules[0x80 / 4];
static int* g_fakeRulesPtr = g_fakeRules;
static int g_hudState = 0;   // 0 untried, 1 patched, -1 failed
static char* g_client = nullptr;

static bool HudBytes(char* at, const unsigned char* want, size_t n) {
    __try { return memcmp(at, want, n) == 0; } __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
}
static bool HudWrite(char* at, const unsigned char* with, size_t n) {
    DWORD old;
    if (!VirtualProtect(at, n, PAGE_EXECUTE_READWRITE, &old)) return false;
    memcpy(at, with, n);
    VirtualProtect(at, n, old, &old);
    FlushInstructionCache(GetCurrentProcess(), at, n);
    return true;
}

// The client player reset queues ss_force_primary_fullscreen 0 or 1 (SIG_ViewResetCall: call [edx+1Ch]).
// Keep the current view during co-op: solo.cfg selects fullscreen before the map loads,
// and the TAB binding temporarily selects PIP. Forward the original command in other modes.
static char* g_viewCall = nullptr;   // the patched call (null: not patched)
static const unsigned char g_viewCommand[] = { 0x8B, 0x01, 0x8B, 0x50, 0x1C, 0xFF, 0xD2 };
// the viewport code's two ConVar parent pointers (ss_force_primary_fullscreen, ss_pipsplit), as its instructions read them
static char** g_viewFullscreenConVar = nullptr;
static char** g_viewPipConVar = nullptr;

static int ClientConVarInt(char** parentPtr) {
    const char* parent = *parentPtr;
    return *reinterpret_cast<const int*>(parent + 0x30);
}

static void __fastcall KeepSoloView(void* engine, void*, const char* command) {
    if (g_soloActive && (ClientConVarInt(g_viewFullscreenConVar) != 0 || ClientConVarInt(g_viewPipConVar) == 2)) return;
    typedef void(__thiscall* ClientCmd)(void*, const char*);
    (*reinterpret_cast<ClientCmd**>(engine))[7](engine, command);
}

static void PatchViewReset() {
    if (g_viewCall) return;
    if (!GetModuleHandleA("client.dll")) return;
    char* call = Sig(SIG_ViewResetCall);
    char** fullscreen = reinterpret_cast<char**>(SigAbs(SIG_ViewFullscreenConVar));
    char** pip = reinterpret_cast<char**>(SigAbs(SIG_ViewPipConVar));
    if (!call || !fullscreen || !pip || !HudBytes(call, g_viewCommand, sizeof(g_viewCommand))) {
        Log("view: client.dll code not found, using scripted fullscreen recovery");
        return;
    }
    g_viewFullscreenConVar = fullscreen;
    g_viewPipConVar = pip;
    unsigned char patch[] = { 0xE8, 0, 0, 0, 0, 0x90, 0x90 };
    const unsigned rel = reinterpret_cast<unsigned>(&KeepSoloView) - reinterpret_cast<unsigned>(call + 5);
    memcpy(patch + 1, &rel, sizeof(rel));
    if (HudWrite(call, patch, sizeof(patch))) { g_viewCall = call; Log("view: guarded fullscreen reset"); }
}

static void UnpatchViewReset() {
    if (!g_viewCall) return;
    HudWrite(g_viewCall, g_viewCommand, sizeof(g_viewCommand));
    g_viewCall = nullptr;
}

// Entrance sign (vgui_screen mp_progress_sign) on the Art Therapy maps: the map's SetMapBranchAndLevel()
// (debug_scripts/mp_coop_transition_list.nut) sends "lobby_select_day 6" and "coop_lobby_select_level 6 N 1". The game
// rules take branch 1..6 for the level command, but lobby_select_day only stores days 0..5 (cmp esi, 5; ja) - in
// server.dll (SIG_DayLimitServer, CPortalMPGameRules +0x25C, networked) and in client.dll's copy (SIG_DayLimitClient,
// C_PortalMPGameRules +0x50). So the current branch stays 0, and the sign (CVGUI_MP_ProgressSignScreen) skips its update
// while it is 0 and keeps the .res defaults "Branch 1", "00", "None". A Valve bug (the DLC course came later): raise
// both limits to 6. The rest is there for day 6: the level command, its 9 levels, the track name, the save's Track6.
// The signature is "mov esi, eax; add esp, 4; cmp esi, 5; ja ..; cmp [..], esi": the limit is the byte at +7.
// Only while solo play is on (SoloDeactivate puts the 5 back): an ordinary co-op game runs the game's code untouched.
static bool g_dayLimitOn = false;
static bool g_dayLimitLogged = false;
static void PatchDayLimit(const char* dll, char* at, unsigned char limit) {
    if (!at) {
        if (limit == 6 && !g_dayLimitLogged) { char m[96]; _snprintf_s(m, sizeof(m), _TRUNCATE, "progress sign: %s code not found, day 6 not patched", dll); Log(m); }
        return;
    }
    if (HudWrite(at + 7, &limit, 1) && limit == 6 && !g_dayLimitLogged) { char m[96]; _snprintf_s(m, sizeof(m), _TRUNCATE, "progress sign: %s lobby_select_day takes day 6", dll); Log(m); }
}
static void PatchProgressSignDay() {
    if (g_dayLimitOn) return;
    PatchDayLimit("server.dll", Sig(SIG_DayLimitServer), 6);
    PatchDayLimit("client.dll", Sig(SIG_DayLimitClient), 6);
    g_dayLimitOn = true;
    g_dayLimitLogged = true;
}
static void UnpatchProgressSignDay() {
    if (!g_dayLimitOn) return;
    PatchDayLimit("server.dll", Sig(SIG_DayLimitServer), 5);
    PatchDayLimit("client.dll", Sig(SIG_DayLimitClient), 5);
    g_dayLimitOn = false;
}

// The native ping trace clips against tractor beams, then represents a beam hit as world geometry.
// Tag that synthetic trace so the menu can offer both riding and walking. A second pass skips
// only the beam loop and saves the game's ordinary ping target for the walking choice.
// (the patched sites: SIG_FunnelTraceSite, SIG_FunnelMenuSite, SIG_FunnelLoopSite, SIG_PortalBranchSite and the menu's
// calls SIG_RadialSetupSite, SIG_RadialSignifySite, SIG_PartnerPingSite, SIG_OwnPingSite - PatchFunnelMenu)
static const char g_funnelContext[] = "World.SoloFunnel";
static const char kCatapultContext[] = "Entity.SoloCatapult";
static char* g_funnelClient = nullptr;   // client.dll once the menu patches are in (null: not installed)
// the game functions the menu hooks call on (looked up by PatchFunnelMenu, which installs nothing without all of them)
static char* g_resolveRadialFn = nullptr;   // the menu's ping trace and context (slot, mode)
static char* g_setupRadialFn = nullptr;     // the menu's setup (context, handle, pos, normal, mode)
static char* g_signifyFn = nullptr;         // the menu's signify (panel, command)
static char* g_localPingFn = nullptr;       // shows a ping on this screen
static void** g_engineClientPtr = nullptr;  // the client's IVEngineClient pointer
static char* g_funnelTraceContinue = nullptr;
static char* g_funnelMenuContinue = nullptr;
static char* g_funnelMenuReady = nullptr;
static char* g_isNoPortalSurface = nullptr;
static char* g_funnelLoopContinue = nullptr;
static char* g_afterFunnelLoop = nullptr;
static int* g_clientFunnelCount = nullptr;

struct RadialTarget {
    float pos[3];
    float normal[3];
    unsigned handle;
};

struct FunnelWalkTarget {
    RadialTarget target;
    bool available;
};

static FunnelWalkTarget g_funnelWalk[2];
static FunnelWalkTarget* g_samplingFunnelWalk = nullptr;
// the menu section the game would have taken without the beam (the same pass as g_funnelWalk): an entity inside the
// beam (a cube riding the funnel) takes its own menu instead of the funnel's (SetupFunnelRadial)
static char g_funnelWalkContext[2][64];
static char* g_samplingFunnelWalkContext = nullptr;

// A ping on an open portal: client SIG_PortalBranchSite takes the portal's menu (Portal.Orange / Portal.Blue) as soon as the ray
// meets a portal (UTIL_Portal_FirstAlongRay) and never looks at tractor beams. A second pass skips that branch with the
// trace cut at the portal (PortalBranch) so the beam loop runs: a beam on the ray before the portal gives the menu
// "Portal.Orange.SoloFunnel" / "Portal.Blue.SoloFunnel" (radialmenu_solo.txt: the portal's wedges and funnel_ride), its
// funnel_ride sent at the point on the beam (SignifyFunnelRadial).
static char* g_portalBranchContinue = nullptr;   // the portal's menu (right after the patched 6 bytes)
static char* g_portalBranchNone = nullptr;       // no portal on the ray (the je's target)
static FunnelWalkTarget g_portalFunnel[2];
static FunnelWalkTarget* g_samplingPortalFunnel = nullptr;
static bool g_menuPortalFunnel = false;   // the menu open now is a portal's with a funnel in front of it

static int RadialSlot() {
    void* engine = *g_engineClientPtr;
    typedef int(__thiscall* GetActiveSlot)(void*);
    return (*reinterpret_cast<GetActiveSlot**>(engine))[0x1FC / sizeof(void*)](engine);
}

// the ping menu's wait (countdown) while stacking: the seconds the wheel set (PatchWaitWheel, further down); 3 again each
// time the menu opens, latched by the menu's signify and handed to the script with the ping (ClientCommand)
static int g_waitSecs = 3;
static int g_signifyWait = 0;
static bool g_nowHeld = false;   // the now key is down (solo_now, ClientCommand)
// The now ping key (+solo_nowmenu: the ping menu with the now key down) is down. Its release comes before the ping the
// menu sends as it closes (the alias's "cmd1 solo_nowmenu 0" goes out at once, the menu's signify through the command
// buffer after it), so the first signify within kNowMenuLateMs of the release still counts as made with the key down.
static bool g_nowMenu = false;
static ULONGLONG g_nowMenuUpAt = 0;
static const ULONGLONG kNowMenuLateMs = 500;
// the now key as the scripts see it (the ping menu's hand icons, N's other end): either key
static void NowKeyPush() {
    ServerCommand(g_nowHeld || g_nowMenu ? "script if (\"SoloNowKey\" in getroottable()) SoloNowKey(1)\n"
                                         : "script if (\"SoloNowKey\" in getroottable()) SoloNowKey(0)\n");
}
// a ping's signify: was a now key down when it was made (the late window used up)
static bool NowForSignify() {
    const bool late = g_nowMenuUpAt && GetTickCount64() - g_nowMenuUpAt < kNowMenuLateMs;
    g_nowMenuUpAt = 0;
    return g_nowHeld || g_nowMenu || late;
}
static int g_stackWaitPicked = 3;   // the seconds of the last wait put on the stack with the ping menu (PartnerPing)
static bool g_stackStacking = false;   // the stack box is up and taking pings (solo_stackhud with SkTitle=1 / SkUTitle=1)
static bool g_stackTall = false;       // the taller box (a second icon row, SkU*: tools/stackhud.py)
// What the bot holds (the script: use.nut SoloBotHandsTick, solo_bothands): 0 nothing, 1 a cube, 2 a reflection cube -
// while stacking, what it will hold once the stacked actions are done
static int g_botHands = 0;
// The bot follows the human (the script: follow.nut SoloFollowTick, solo_follow 1/0): the wait wedge outside stack mode
// is then "stop following" (RadialFollowIcon)
static bool g_following = false;
static const char* RadialFollowIcon() { return g_following ? "solo/cmd_follow_stop" : "solo/cmd_follow"; }
// The ping menu last opened on a floor button (its section "Entity.prop_floor_button" ..., set in SetupFunnelRadial):
// the human's move_here ping from it is "stand on the button" and shows that icon (ShowPing). The floor button
// sections' own icons (radialmenu_solo.txt) are fixed: West button_press puts a cube on it, South move_here stands on it.
static bool g_menuOnFloorButton = false;
static bool g_pingOwn = false;   // ShowPing is drawing the human's own ping (OwnPing)
static bool FloorButtonContext(const char* context) {
    return context && (strcmp(context, "Entity.prop_floor_button") == 0 || strcmp(context, "Entity.prop_floor_cube_button") == 0 ||
                       strcmp(context, "Entity.prop_under_floor_button") == 0 || strcmp(context, "Entity.prop_floor_ball_button") == 0);
}

// The quick ping (setting quickping = auto): a tap of the ping key sends the menu's centre, "look"; it goes out as the
// wedge the target obviously asks for instead (SignifyFunnelRadial), and the centre wedge shows that wedge's icon
// (RadialHandIcons). The section the menu took last (SetupFunnelRadial) says what the target is:
//   portalable wall / ceiling   the portal the script picks (solo_autoslot: radial.nut SoloAutoPortalSlot)
//   floor                       move_here
//   button                      press it
//   floor button                stand on it; with a cube in hand put it on the button
//   cube                        pick it up (the script makes it a put-down on the cube the bot carries)
//   open portal                 walk in (portal_enter)
//   aerial faith plate          ride it (catapult_ride)
// Anything else (no-portal walls, turrets, levers, funnels, goo) stays a look, and so does every
// target but a floor button while the bot holds a reflection cube (the look bends the laser then).
static int g_autoSlot = 0;                  // the script's next quick ping portal (solo_autoslot): 0 portal 1, 1 portal 2
static char g_menuContext[64] = "";         // the section the ping menu took last (SetupFunnelRadial)
static bool g_signifyAuto = false;          // the signify just sent was a quick ping made into an action (ClientCommand)
static bool SettingIs(const char* key, const char* value);
static bool ContextIs(const char* context, const char* prefix) {
    const size_t n = strlen(prefix);
    return strncmp(context, prefix, n) == 0 && (context[n] == 0 || context[n] == '.');
}
static const char* AutoPingCommand() {
    if (!SettingIs("quickping", "auto")) return nullptr;
    const char* c = g_menuContext;
    if (FloorButtonContext(c)) return g_botHands != 0 ? "button_press" : "move_here";
    if (g_botHands == 2) return nullptr;
    if (ContextIs(c, "Entity.prop_button") || ContextIs(c, "Entity.prop_under_button")) return "button_tall_press";
    if (ContextIs(c, "Entity.prop_weighted_cube")) return "box_pickup";
    if (ContextIs(c, "World.Wall") || ContextIs(c, "World.Ceiling")) return g_autoSlot == 1 ? "portal_place_floor" : "portal_place_wall";
    if (ContextIs(c, "World.Floor") || ContextIs(c, "World.NoPortal_Floor")) return "move_here";
    // an open portal: walk in (not the one with a funnel before it, "Portal.*.SoloFunnel": that stays a look)
    if (strcmp(c, "Portal.Orange") == 0 || strcmp(c, "Portal.Blue") == 0) return "portal_enter";
    if (strcmp(c, kCatapultContext) == 0) return "catapult_ride";
    return nullptr;
}

// The ping menu's icon that hangs on what the bot holds, set on the menu's buttons right after the menu takes its
// section (radialmenu_solo.txt gives the empty-handed one): the look wedge with a reflection cube in hand (the bot bends the
// laser).
// The menu as the game's setup (SIG_SetupRadial) finds it: CHud for the active slot (SIG_GetHud, -1),
// FindElement("CRadialMenu") (SIG_FindHudElement); its 9 CRadialButton* at +0x1C4, a button's command (vfunc 0x3F8 ->
// KeyValues, SIG_KeyValuesGetString), its icon CRadialButton::SetImage (SIG_RadialButtonSetImage, as the wait wheel).
static void RadialHandIcons() {
    if (!g_funnelClient) return;
    char* getHud = Sig(SIG_GetHud);
    char* findElement = Sig(SIG_FindHudElement);
    char* getString = Sig(SIG_KeyValuesGetString);
    char* setImage = Sig(SIG_RadialButtonSetImage);
    if (!getHud || !findElement || !getString || !setImage) return;
    __try {
        typedef void*(__cdecl * GetHudFn)(int);
        typedef char*(__thiscall * FindFn)(void*, const char*);
        void* hud = reinterpret_cast<GetHudFn>(getHud)(-1);
        if (!hud) return;
        char* menu = reinterpret_cast<FindFn>(findElement)(hud, "CRadialMenu");
        if (!menu) return;
        typedef void*(__thiscall * GetCommand)(void*);
        typedef const char*(__thiscall * GetString)(void*, const char*, const char*);
        typedef void(__thiscall * SetImage)(void*, const char*);
        // the quick ping's action (AutoPingCommand): its wedge's icon goes on the centre
        const char* autoCmd = AutoPingCommand();
        static char autoIcon[96];
        autoIcon[0] = 0;
        if (autoCmd) for (int i = 0; i < 9; i++) {
            char* button = *reinterpret_cast<char**>(menu + 0x1C4 + 4 * i);
            if (!button) continue;
            void* kv = (*reinterpret_cast<GetCommand**>(button))[0x3F8 / 4](button);
            if (!kv) continue;
            const char* c = reinterpret_cast<GetString>(getString)(kv, "command", "");
            if (c && strcmp(c, autoCmd) == 0) {
                const char* ic = reinterpret_cast<GetString>(getString)(kv, "icon", "");
                if (ic && *ic) strncpy_s(autoIcon, sizeof(autoIcon), ic, _TRUNCATE);
                break;
            }
        }
        for (int i = 0; i < 9; i++) {
            char* button = *reinterpret_cast<char**>(menu + 0x1C4 + 4 * i);
            if (!button) continue;
            void* kv = (*reinterpret_cast<GetCommand**>(button))[0x3F8 / 4](button);
            if (!kv) continue;
            const char* c = reinterpret_cast<GetString>(getString)(kv, "command", "");
            const char* icon = nullptr;
            if (c && strcmp(c, "look") == 0) icon = autoIcon[0] ? autoIcon : (g_botHands == 2 ? "solo/cmd_laser_cube" : "hud/commands/generic_look");
            if (c && strcmp(c, "countdown") == 0 && !g_stackStacking) icon = RadialFollowIcon();
            if (icon) reinterpret_cast<SetImage>(setImage)(button, icon);
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("radial: hand icons fault"); }
}

// The ping menu sections that take a funnel's ride as well (radialmenu_solo.txt "<context>.SoloFunnel": the context's own
// wedges and funnel_ride); any other World.* context takes the funnel's own menu; the rest (entities) none.
static const char* FunnelExtraContext(const char* context) {
    static const char* const kExtra[][2] = {
        { "Portal.Orange", "Portal.Orange.SoloFunnel" }, { "Portal.Blue", "Portal.Blue.SoloFunnel" },
        { "World.Wall", "World.Wall.SoloFunnel" }, { "World.Floor", "World.Floor.SoloFunnel" },
        { "World.Ceiling", "World.Ceiling.SoloFunnel" },
    };
    if (!context) return nullptr;
    for (const auto& e : kExtra) if (strcmp(context, e[0]) == 0) return e[1];
    if (strncmp(context, "World.", 6) == 0 && strcmp(context, g_funnelContext) != 0) return g_funnelContext;
    return nullptr;
}
static bool RidingFunnelTarget(float* outPos, float* outNormal);
static bool InClientFunnel(const float* p, float slack);

static void __cdecl SetupFunnelRadial(const char* context, unsigned handle, const float* pos, const float* normal, int mode) {
    if (!g_samplingFunnelWalk) g_waitSecs = 3;
    if (g_samplingFunnelWalk) {
        RadialTarget& target = g_samplingFunnelWalk->target;
        memcpy(target.pos, pos, sizeof(target.pos));
        memcpy(target.normal, normal, sizeof(target.normal));
        target.handle = handle;
        g_samplingFunnelWalk->available = true;
        if (g_samplingFunnelWalkContext) strncpy_s(g_samplingFunnelWalkContext, 64, context ? context : "", _TRUNCATE);
        return;
    }
    if (g_samplingPortalFunnel) {
        if (strcmp(context, g_funnelContext) == 0) {
            RadialTarget& target = g_samplingPortalFunnel->target;
            memcpy(target.pos, pos, sizeof(target.pos));
            memcpy(target.normal, normal, sizeof(target.normal));
            target.handle = handle;
            g_samplingPortalFunnel->available = true;
        }
        return;
    }

    if (g_soloActive && mode == 0) g_menuPortalFunnel = false;
    float ridePos[3], rideNormal[3];
    if (g_soloActive && mode == 0) {
        const int slot = RadialSlot();
        if (slot >= 0 && slot < 2) {
            g_portalFunnel[slot].available = false;
            const char* extra = FunnelExtraContext(context);
            const bool portal = strncmp(context, "Portal.", 7) == 0;
            if (extra && portal) {
                typedef bool(__cdecl* ResolveRadial)(int, int);
                const auto resolve = reinterpret_cast<ResolveRadial>(g_resolveRadialFn);
                g_samplingPortalFunnel = &g_portalFunnel[slot];
                resolve(slot, mode);
                g_samplingPortalFunnel = nullptr;
                if (g_portalFunnel[slot].available) {
                    context = extra;
                    g_menuPortalFunnel = true;
                }
            }
            // riding a funnel and looking along it: the ping ray starts inside the beam, which the beam loop skips
            // (start solid), so the menu offers the ride on the beam the human is in
            if (extra && !g_menuPortalFunnel && RidingFunnelTarget(ridePos, rideNormal)) {
                if (extra == g_funnelContext) {
                    // no section of its own: the funnel's menu, its move wedge (funnel_walk) going to the original target
                    context = g_funnelContext;
                    pos = ridePos;
                    normal = rideNormal;
                    handle = 0xFFFFFFFFu;
                } else {
                    RadialTarget& target = g_portalFunnel[slot].target;
                    memcpy(target.pos, ridePos, sizeof(target.pos));
                    memcpy(target.normal, rideNormal, sizeof(target.normal));
                    target.handle = 0xFFFFFFFFu;
                    g_portalFunnel[slot].available = true;
                    context = extra;
                    g_menuPortalFunnel = true;
                }
            }
            g_funnelWalk[slot].available = false;
            if (strcmp(context, g_funnelContext) == 0) {
                typedef bool(__cdecl* ResolveRadial)(int, int);
                const auto resolve = reinterpret_cast<ResolveRadial>(g_resolveRadialFn);
                g_funnelWalkContext[slot][0] = 0;
                g_samplingFunnelWalk = &g_funnelWalk[slot];
                g_samplingFunnelWalkContext = g_funnelWalkContext[slot];
                resolve(slot, mode);
                g_samplingFunnelWalk = nullptr;
                g_samplingFunnelWalkContext = nullptr;
                // the beam hides what is inside it from the ping ray: a cube the human aims at in the beam gets its own
                // wedges with the funnel's ride (radialmenu_solo.txt "Entity.prop_weighted_cube.SoloFunnel"), so it can
                // be picked up out of the funnel; funnel_ride is sent at the point on the beam (SignifyFunnelRadial)
                static const char* const kInFunnel[][2] = {
                    { "Entity.prop_weighted_cube", "Entity.prop_weighted_cube.SoloFunnel" },
                };
                const char* inFunnel = nullptr;
                for (const auto& e : kInFunnel) if (strcmp(g_funnelWalkContext[slot], e[0]) == 0) inFunnel = e[1];
                const FunnelWalkTarget& behind = g_funnelWalk[slot];
                if (behind.available && inFunnel && InClientFunnel(behind.target.pos, 32.0f)) {
                    char msg[128];
                    _snprintf_s(msg, sizeof(msg), _TRUNCATE, "radial: %s inside a funnel, its menu with the funnel's ride",
                                g_funnelWalkContext[slot]);
                    Log(msg);
                    RadialTarget& ride = g_portalFunnel[slot].target;
                    memcpy(ride.pos, pos, sizeof(ride.pos));
                    memcpy(ride.normal, normal, sizeof(ride.normal));
                    ride.handle = handle;
                    g_portalFunnel[slot].available = true;
                    g_menuPortalFunnel = true;
                    context = inFunnel;
                    pos = behind.target.pos;
                    normal = behind.target.normal;
                    handle = behind.target.handle;
                    g_funnelWalk[slot].available = false;
                }
            }
        }
    }
    typedef void(__cdecl* SetupRadial)(const char*, unsigned, const float*, const float*, int);
    const auto setup = reinterpret_cast<SetupRadial>(g_setupRadialFn);
    if (g_soloActive) strncpy_s(g_menuContext, sizeof(g_menuContext), context ? context : "", _TRUNCATE);
    setup(context, handle, pos, normal, mode);
    if (g_soloActive && mode == 0) {
        g_menuOnFloorButton = FloorButtonContext(context);
        RadialHandIcons();
    }
}

static void __fastcall SignifyFunnelRadial(void* panel, void*, const char* command) {
    typedef void(__thiscall* Signify)(void*, const char*);
    const auto signify = reinterpret_cast<Signify>(g_signifyFn);
    // the quick ping: sent, and drawn, as the action its target asks for (AutoPingCommand)
    g_signifyAuto = false;
    if (g_soloActive && command && strcmp(command, "look") == 0) {
        const char* autoCmd = AutoPingCommand();
        if (autoCmd) {
            char m[160];
            _snprintf_s(m, sizeof(m), _TRUNCATE, "radial: quick ping on %s -> %s", g_menuContext, autoCmd);
            Log(m);
            command = autoCmd;
            g_signifyAuto = true;
            g_menuOnFloorButton = FloorButtonContext(g_menuContext);   // (the stand-on-it icon: ShowPing)
        }
    }
    // the wait wedge outside stack mode is "follow" (its icon: RadialShowFollow), "follow_stop" while the bot follows
    // (solo_follow): sent, and drawn, as that command
    if (command && strcmp(command, "countdown") == 0 && !g_stackStacking) command = g_following ? "follow_stop" : "follow";
    if (command && strcmp(command, "countdown") == 0) g_signifyWait = g_stackStacking ? g_waitSecs : 0;
    if (command && strcmp(command, "countdown") == 0 && g_stackStacking) g_stackWaitPicked = g_waitSecs;
    if (g_soloActive && g_menuPortalFunnel && command && strcmp(command, "funnel_ride") == 0) {
        // the portal's menu with a funnel before it: ride from the point on the beam, not the portal's
        const int slot = RadialSlot();
        if (slot >= 0 && slot < 2 && g_portalFunnel[slot].available) {
            char* fields = static_cast<char*>(panel) + 0x21C;
            RadialTarget original;
            memcpy(&original, fields, sizeof(original));
            memcpy(fields, &g_portalFunnel[slot].target, sizeof(RadialTarget));
            signify(panel, command);
            memcpy(fields, &original, sizeof(original));
            return;
        }
    }
    if (!g_soloActive || strcmp(command, "funnel_walk") != 0) {
        signify(panel, command);
        return;
    }

    const int slot = RadialSlot();
    // Match the game's unresolved point when the trace behind the beam hits nothing.
    const RadialTarget noHit = { { FLT_MAX, FLT_MAX, FLT_MAX }, { 0, 0, 0 }, 0xFFFFFFFFu };
    const RadialTarget& target = slot >= 0 && slot < 2 && g_funnelWalk[slot].available
        ? g_funnelWalk[slot].target : noHit;
    char* fields = static_cast<char*>(panel) + 0x21C; // position, normal, entity handle
    RadialTarget original;
    memcpy(&original, fields, sizeof(original));
    memcpy(fields, &target, sizeof(target));
    signify(panel, command);
    memcpy(fields, &original, sizeof(original));
}

// client SIG_LocalPing shows a ping on this screen: (target entity, pos, normal, pinger entindex, command, time) - the command's
// icon over the spot (icon_<command>), the HUD click; a countdown with a time still to come lines up countdown_3 .. go
// one second apart. The ping menu calls it for the human's own pings; the server's AddLocator message for the others.
typedef void(__cdecl* LocalPingFn)(void* target, const float* pos, const float* normal, int pinger, const char* command, float t);

// The partner's pings (the server's AddLocator message, client SIG_PartnerPingSite -> SIG_LocalPing) - for the human, the bot's pings: a
// stacked action as the bot does it (solo_pingshow). A stacked wait counts down with them, one ping a second
// (countdown_N .. countdown_1, countdown_go: icon_countdown_N, the low click). The game knows countdown_1..3; 4..9 are
// shown as its countdown_3 with the icon's name switched to icon_countdown_N for the call (scripts/signifier_textures.txt
// maps those to materials/vgui/solo/countdown_N).
// A countdown ping comes back this way to the human too (the menu sends it with a time, 0.3 s): while stacking it is a
// wait put on the stack, not a countdown now - only its seconds show (countdown_N, N the wheel's: g_stackWaitPicked).
// (the game's "icon_countdown_3": SIG_Countdown3Icon)

// Our own ping commands are not among the game's: SIG_LocalPing picks the icon by comparing the command with its own
// list (look, move_here, .. confused) and draws nothing for any other (it falls through to its end). They are
// shown as a look ping with the icon's name switched for the call: the "icon_look" the look branch pushes
// (SIG_LookIconPush: push imm32) points at icon_<command> instead (scripts/signifier_textures.txt maps those to materials/vgui/solo/*):
//   lever_pull     the lever's ping menu (radialmenu_solo.txt "Entity.SoloLever")        -> cmd_lever
//   catapult_ride  the faith plate's (radialmenu_solo.txt "Entity.SoloCatapult")         -> cmd_catapult
//   funnel_ride    the funnel's (radialmenu_solo.txt "World.SoloFunnel")                 -> cmd_funnel_ride
//   bot_die        goo or a deadly pit's (radialmenu_solo.txt "World.SoloHazard")        -> cmd_bot_die
//   follow         the wait wedge outside stack mode (SignifyFunnelRadial)          -> cmd_follow
//   follow_stop    the same wedge while the bot follows                             -> cmd_follow_stop
// SIG_PingMarkFlag: mov bl, 1 - the ping gets its floor mark (tested a little further on: test bl, bl)
static const unsigned char kPingMarkOn[] = { 0xB3, 0x01 };
static char* g_lookIconPush = nullptr;    // push "icon_look" (null: our own icons are drawn as plain look pings)
static char* g_lookIconName = nullptr;    // the game's "icon_look" it pushes
static char* g_pingMarkFlag = nullptr;    // mov bl, 1
static char* g_countdown3Icon = nullptr;  // the game's "icon_countdown_3"
static const struct { const char* command; const char* icon; } kOwnPingIcons[] = {
    { "lever_pull", "icon_lever_pull" },
    { "catapult_ride", "icon_catapult_ride" },
    { "funnel_ride", "icon_funnel_ride" },
    { "bot_die", "icon_bot_die" },
    { "follow", "icon_follow" },
    { "follow_stop", "icon_follow_stop" },
};

static void ShowPing(void* target, const float* pos, const float* normal, int pinger, const char* command, float t) {
    const auto ping = reinterpret_cast<LocalPingFn>(g_localPingFn);
    {
        char line[160];
        _snprintf_s(line, sizeof(line), _TRUNCATE, "ping shown: %s by %d at %.1f %.1f %.1f (t %.2f)", command ? command : "?", pinger,
                    pos ? pos[0] : 0.0f, pos ? pos[1] : 0.0f, pos ? pos[2] : 0.0f, t);
        Log(line);
    }
    // the funnel menu's move (funnel_walk: past the funnel onto the floor behind it) is not one of the game's commands
    // either: it is drawn as the game's own move ping (its icon, click and floor mark)
    if (command && strcmp(command, "funnel_walk") == 0) command = "move_here";
    const char* icon = nullptr;
    for (const auto& own : kOwnPingIcons)
        if (command && strcmp(command, own.command) == 0) icon = own.icon;
    // a floor button: its press wedge puts a cube on it, the human's move_here from its menu stands on it; by what the bot
    // holds (solo_bothands): a look ping with a reflection cube bends the laser
    if (command && strcmp(command, "button_press") == 0) icon = "icon_floor_put";
    if (command && strcmp(command, "move_here") == 0 && g_pingOwn && g_menuOnFloorButton) icon = "icon_floor_stand";
    if (command && strcmp(command, "look") == 0 && g_botHands == 2) icon = "icon_laser_cube";
    // bot_die and follow: the icon alone, no floor mark under it (the "command_target_ping" particle, drawn only while
    // the icon branch's `mov bl, 1` (SIG_PingMarkFlag) holds; made `mov bl, 0` for this call) - follow is no place
    bool noMark = false;
    if (command && (strcmp(command, "bot_die") == 0 || strncmp(command, "follow", 6) == 0)) {
        static const unsigned char markOff[] = { 0xB3, 0x00 };
        char* site = g_pingMarkFlag;
        if (site && HudBytes(site, kPingMarkOn, sizeof(kPingMarkOn)) && HudWrite(site, markOff, sizeof(markOff))) noMark = true;
        else Log("radial: ping floor mark flag not found - the ping keeps its mark");
    }
    // (no restoring object: __try below rules out unwinding - each way out puts the byte back)
    if (icon && g_lookIconPush) {
        char* imm = g_lookIconPush + 1;
        const unsigned look = reinterpret_cast<unsigned>(g_lookIconName);
        const unsigned name = reinterpret_cast<unsigned>(icon);
        unsigned char want[5] = { 0x68 };
        memcpy(want + 1, &look, sizeof(look));
        if (HudBytes(imm - 1, want, sizeof(want)) && HudWrite(imm, reinterpret_cast<const unsigned char*>(&name), sizeof(name))) {
            __try { ping(target, pos, normal, pinger, "look", t); } __except (EXCEPTION_EXECUTE_HANDLER) { Log("radial: own ping icon fault"); }
            HudWrite(imm, reinterpret_cast<const unsigned char*>(&look), sizeof(look));
            if (noMark) HudWrite(g_pingMarkFlag, kPingMarkOn, sizeof(kPingMarkOn));
            return;
        }
        command = "look";
    }
    if (icon) command = "look";
    ping(target, pos, normal, pinger, command, t);
    if (noMark) HudWrite(g_pingMarkFlag, kPingMarkOn, sizeof(kPingMarkOn));
}

// The human's own ping (the ping menu's signify, client SIG_OwnPingSite -> SIG_LocalPing)
// A move ping is put on the nearest catwalk / light bridge on the ray before the menu's own call draws it: the ping
// ray passes gratings, solid catwalk models and bridges, a body stops on them (the script sends the bot there with the
// same trace: radial.nut SoloPingBodyFloor). Done inside the menu's call, so the icon, the click and the floor mark come
// once, on the human's screen, as the game draws them (a second draw added a second ping; drawn later, from the server's
// frame, it went to another split screen slot).
// The ray starts where the menu's own ping trace starts (SIG_ResolveRadial): the local player's EyePosition
// (C_BasePlayer vtable 0x27C, a Vector returned through a hidden pointer). Local player: client SIG_GetLocalPlayer
// (C_BasePlayer::GetLocalPlayer(-1)).
static char* g_getLocalPlayerFn = nullptr;
static char* g_eyeVectorsFn = nullptr;
static constexpr unsigned SOLO_PING_BODY_MASK = 0x1 | 0x2 | 0x8 | 0x4000;   // solid, window, grate, moveable (= radial.nut)
// A move ping on a portal carries the portal and no point (FLT_MAX): the menu's ping ray went through it. Its ray is the
// eye along the view (C_BasePlayer::EyeVectors, client SIG_EyeVectors, thiscall (Vector* fwd, Vector* right, Vector* up)).
// Our trace does not see portals: it meets the surface the portal is on, which is no floor before the portal. Only what
// a portal cannot be on counts there - an entity (a light bridge), a grating, a model (a catwalk: "**studio**").
// World player clips that fill a hole level with the floor around it (the floor data's SoloWorldClipFloors, sent by the
// script: solo_radial_clipfloor, solo/bot.nut SoloSendHazardTargets). A body stands on them though the body mask leaves
// clips out (a clip over a pit is no floor: mp_coop_teambts). Report 65: a Puzzle Maker grating laid over goo is such a
// 4u clip slab under a picture with no collision - the ping went through it into the goo and got the goo's menu.
struct ClipFloorBox { float lo[2], hi[2], z; };
static std::vector<ClipFloorBox> g_clipFloors;
static constexpr unsigned SOLO_CONTENTS_PLAYERCLIP = 0x10000;
static bool OnClipFloor(const float* p) {
    for (const ClipFloorBox& b : g_clipFloors)
        if (p[0] >= b.lo[0] - 1.0f && p[0] <= b.hi[0] + 1.0f && p[1] >= b.lo[1] - 1.0f && p[1] <= b.hi[1] + 1.0f && fabsf(p[2] - b.z) < 2.0f)
            return true;
    return false;
}
static bool PingBodyFloor(const float* aim, float* out, bool viaPortal) {
    if (!g_enginetrace || !g_funnelClient || !g_getLocalPlayerFn || !g_eyeVectorsFn) return false;
    typedef void*(__cdecl * LocalFn)(int);
    void* player = reinterpret_cast<LocalFn>(g_getLocalPlayerFn)(-1);
    if (!player) return false;
    typedef float*(__thiscall * EyeFn)(void*, float*);
    float eyeBuf[3];
    const float* eye = reinterpret_cast<EyeFn>((*reinterpret_cast<void***>(player))[0x27C / 4])(player, eyeBuf);
    float far_[3];
    const float* pos = aim;
    if (viaPortal) {
        float fwd[3] = {};
        typedef void(__thiscall * EyeVecFn)(void*, float*, float*, float*);
        reinterpret_cast<EyeVecFn>(g_eyeVectorsFn)(player, fwd, nullptr, nullptr);
        if (fwd[0] * fwd[0] + fwd[1] * fwd[1] + fwd[2] * fwd[2] < 0.5f) return false;
        for (int i = 0; i < 3; i++) far_[i] = eye[i] + fwd[i] * 8192.0f;
        pos = far_;
    }
    float d[3] = { pos[0] - eye[0], pos[1] - eye[1], pos[2] - eye[2] };
    const float len = sqrtf(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
    if (len < 64.0f) return false;
    const float dir[3] = { d[0] / len, d[1] / len, d[2] / len };
    SoloSkipFilter filter;
    if (g_edictBase) filter.skip = EdictEnt(g_edictBase + g_edictSize);   // the human (player 1)
    // and the bot (player 2): its head is no floor to send it to (report 56: aimed past the bot rising in a funnel, the
    // move ping went onto its head, inside the beam it rode)
    if (g_edictBase) filter.partner = EdictEnt(g_edictBase + 2 * g_edictSize);
    filter.held = HeldSkipEnt();   // and the cube in the human's hands
    typedef void(__thiscall * TraceRayFn)(void*, const SoloRay&, unsigned int, void*, void*);
    // Something standing on the way that the ping ray went through (a glass pane in front of a grating: mp_coop_start's
    // goo room behind its window) is no floor, and the ping went on past it: look on from just behind it.
    float start[3] = { eye[0], eye[1], eye[2] };
    bool found = false;
    float reach = len;   // how far along the ray a clip floor may be: up to the body floor found, or the portal
    for (int pass = 0; pass < 4; pass++) {
        SoloRay ray = {};
        for (int i = 0; i < 3; i++) { ray.start[i] = start[i]; ray.delta[i] = pos[i] - start[i]; }
        ray.isRay = ray.isSwept = true;
        alignas(16) char tr[256] = {};
        reinterpret_cast<TraceRayFn>((*reinterpret_cast<void***>(g_enginetrace))[5])(g_enginetrace, ray, SOLO_PING_BODY_MASK, &filter, tr);
        const float* end = reinterpret_cast<const float*>(tr + 12);
        const float* normal = reinterpret_cast<const float*>(tr + 24);
        const float frac = *reinterpret_cast<const float*>(tr + 44);
        const float e[3] = { pos[0] - end[0], pos[1] - end[1], pos[2] - end[2] };
        if (frac >= 0.999f || e[0] * e[0] + e[1] * e[1] + e[2] * e[2] <= 24.0f * 24.0f) break;
        const float at = (end[0] - eye[0]) * dir[0] + (end[1] - eye[1]) * dir[1] + (end[2] - eye[2]) * dir[2];
        if (viaPortal) {
            void* hitEnt = *reinterpret_cast<void* const*>(tr + 76);
            const int contents = *reinterpret_cast<const int*>(tr + 48);
            const char* surface = *reinterpret_cast<const char* const*>(tr + 60);
            void* world = g_edictBase ? EdictEnt(g_edictBase) : nullptr;
            const bool notPortalable = (hitEnt && hitEnt != world) || (contents & 0x8) || (surface && strcmp(surface, "**studio**") == 0);
            // the portal's own surface (or anything a portal could be on): the ping ray reached the portal first
            if (!notPortalable) { reach = at; break; }
        }
        if (normal[2] > 0.7f) {
            for (int i = 0; i < 3; i++) out[i] = end[i];
            found = true;
            reach = at;
            break;
        }
        for (int i = 0; i < 3; i++) start[i] = end[i] + dir[i] * 2.0f;
    }
    // a clip floor nearer than that (the body mask left it out): the clips alone, from the eye. Other clips on the way
    // (report 68: the railing clip at the edge of the ledge the human looked down from) are looked past.
    if (!g_clipFloors.empty()) {
        float cs[3] = { eye[0], eye[1], eye[2] };
        for (int pass = 0; pass < 6; pass++) {
            SoloRay ray = {};
            for (int i = 0; i < 3; i++) { ray.start[i] = cs[i]; ray.delta[i] = pos[i] - cs[i]; }
            ray.isRay = ray.isSwept = true;
            alignas(16) char tr[256] = {};
            reinterpret_cast<TraceRayFn>((*reinterpret_cast<void***>(g_enginetrace))[5])(g_enginetrace, ray, SOLO_CONTENTS_PLAYERCLIP, &filter, tr);
            const float* end = reinterpret_cast<const float*>(tr + 12);
            const float* normal = reinterpret_cast<const float*>(tr + 24);
            const float frac = *reinterpret_cast<const float*>(tr + 44);
            if (frac >= 0.999f) break;
            const float e[3] = { pos[0] - end[0], pos[1] - end[1], pos[2] - end[2] };
            const float at = (end[0] - eye[0]) * dir[0] + (end[1] - eye[1]) * dir[1] + (end[2] - eye[2]) * dir[2];
            if (at >= reach - 1.0f || e[0] * e[0] + e[1] * e[1] + e[2] * e[2] <= 24.0f * 24.0f) break;
            if (normal[2] > 0.7f && OnClipFloor(end)) {
                for (int i = 0; i < 3; i++) out[i] = end[i];
                return true;
            }
            for (int i = 0; i < 3; i++) cs[i] = end[i] + dir[i] * 2.0f;
        }
    }
    return found;
}
// The human inside a tractor beam, looking along it: the ray from the eye stays in the beam for SOLO_RIDE_LOOK units.
// The beams as the menu's trace loops over them (client SIG_FunnelLoopSite): count g_clientFunnelCount, list
// g_clientFunnelList (SIG_FunnelList; each -0xA8C to the entity), the beam's ends at +0xAA4 / +0xAB0, its radius +0xAC0. The point handed on is on the beam's surface ahead (as
// a native beam hit: the script's SoloDirectFunnelPing matches it to the segment), the normal out of the beam.
static constexpr float SOLO_RIDE_LOOK = 128.0f;
static char*** g_clientFunnelList = nullptr;
// p inside one of the client's tractor beams (its radius + slack, its length + slack)
static bool InClientFunnel(const float* p, float slack) {
    if (!g_clientFunnelCount || !g_clientFunnelList) return false;
    __try {
        const int count = *g_clientFunnelCount;
        char** list = *g_clientFunnelList;
        if (!list || count <= 0 || count > 64) return false;
        for (int i = 0; i < count; i++) {
            if (!list[i]) continue;
            const char* ent = list[i] - 0xA8C;
            const float* s = reinterpret_cast<const float*>(ent + 0xAA4);
            const float* e = reinterpret_cast<const float*>(ent + 0xAB0);
            const float r = *reinterpret_cast<const float*>(ent + 0xAC0);
            float u[3] = { e[0] - s[0], e[1] - s[1], e[2] - s[2] };
            const float len = sqrtf(u[0] * u[0] + u[1] * u[1] + u[2] * u[2]);
            if (len < 1.0f || r < 8.0f || r > 200.0f) continue;
            for (float& c : u) c /= len;
            const float rel[3] = { p[0] - s[0], p[1] - s[1], p[2] - s[2] };
            const float t = rel[0] * u[0] + rel[1] * u[1] + rel[2] * u[2];
            if (t < -slack || t > len + slack) continue;
            const float w[3] = { rel[0] - u[0] * t, rel[1] - u[1] * t, rel[2] - u[2] * t };
            const float rr = r + slack;
            if (w[0] * w[0] + w[1] * w[1] + w[2] * w[2] <= rr * rr) return true;
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("radial: funnel inside fault"); }
    return false;
}
static bool RidingFunnelTarget(float* outPos, float* outNormal) {
    if (!g_funnelClient || !g_getLocalPlayerFn || !g_eyeVectorsFn || !g_clientFunnelCount || !g_clientFunnelList) return false;
    __try {
        typedef void*(__cdecl * LocalFn)(int);
        void* player = reinterpret_cast<LocalFn>(g_getLocalPlayerFn)(-1);
        if (!player) return false;
        typedef float*(__thiscall * EyeFn)(void*, float*);
        float eyeBuf[3];
        const float* eyeP = reinterpret_cast<EyeFn>((*reinterpret_cast<void***>(player))[0x27C / 4])(player, eyeBuf);
        const float eye[3] = { eyeP[0], eyeP[1], eyeP[2] };
        float fwd[3] = {};
        typedef void(__thiscall * EyeVecFn)(void*, float*, float*, float*);
        reinterpret_cast<EyeVecFn>(g_eyeVectorsFn)(player, fwd, nullptr, nullptr);
        if (fwd[0] * fwd[0] + fwd[1] * fwd[1] + fwd[2] * fwd[2] < 0.5f) return false;
        const int count = *g_clientFunnelCount;
        char** list = *g_clientFunnelList;
        if (!list || count <= 0 || count > 64) return false;
        for (int i = 0; i < count; i++) {
            if (!list[i]) continue;
            const char* ent = list[i] - 0xA8C;
            const float* s = reinterpret_cast<const float*>(ent + 0xAA4);
            const float* e = reinterpret_cast<const float*>(ent + 0xAB0);
            const float r = *reinterpret_cast<const float*>(ent + 0xAC0);
            float u[3] = { e[0] - s[0], e[1] - s[1], e[2] - s[2] };
            const float len = sqrtf(u[0] * u[0] + u[1] * u[1] + u[2] * u[2]);
            if (len < 1.0f || r < 8.0f || r > 200.0f) continue;
            for (float& c : u) c /= len;
            const float rel[3] = { eye[0] - s[0], eye[1] - s[1], eye[2] - s[2] };
            const float t = rel[0] * u[0] + rel[1] * u[1] + rel[2] * u[2];
            if (t < -16.0f || t > len + 16.0f) continue;
            const float w[3] = { rel[0] - u[0] * t, rel[1] - u[1] * t, rel[2] - u[2] * t };
            const float ww = w[0] * w[0] + w[1] * w[1] + w[2] * w[2];
            const float rr = r + 16.0f;   // (the eye of a rider held on the axis is 28u off it; a little slack as the script's)
            if (ww > rr * rr) continue;
            // how far the view stays inside: the side (|w + fp s| = r) and the ends (0 .. len along the axis)
            const float fa = fwd[0] * u[0] + fwd[1] * u[1] + fwd[2] * u[2];
            const float fp[3] = { fwd[0] - u[0] * fa, fwd[1] - u[1] * fa, fwd[2] - u[2] * fa };
            const float a = fp[0] * fp[0] + fp[1] * fp[1] + fp[2] * fp[2];
            float inside = 100000.0f;
            if (a > 1e-6f) {
                const float b = w[0] * fp[0] + w[1] * fp[1] + w[2] * fp[2];
                const float c = ww - rr * rr;
                inside = (-b + sqrtf(b * b - a * c)) / a;
            }
            if (fa > 1e-4f) inside = fminf(inside, (len - t) / fa);
            else if (fa < -1e-4f) inside = fminf(inside, -t / fa);
            if (inside < SOLO_RIDE_LOOK) continue;
            // a point on the surface ahead
            const float ahead = fminf(inside, 192.0f);
            const float q[3] = { eye[0] + fwd[0] * ahead, eye[1] + fwd[1] * ahead, eye[2] + fwd[2] * ahead };
            float tq = (q[0] - s[0]) * u[0] + (q[1] - s[1]) * u[1] + (q[2] - s[2]) * u[2];
            tq = fmaxf(0.0f, fminf(len, tq));
            const float axis[3] = { s[0] + u[0] * tq, s[1] + u[1] * tq, s[2] + u[2] * tq };
            float n[3] = { q[0] - axis[0], q[1] - axis[1], q[2] - axis[2] };
            float nl = sqrtf(n[0] * n[0] + n[1] * n[1] + n[2] * n[2]);
            if (nl < 1.0f) {   // looking straight down the axis: any side
                n[0] = -u[1]; n[1] = u[0]; n[2] = 0.0f;
                if (fabsf(u[2]) > 0.9f) { n[0] = 1.0f; n[1] = 0.0f; }
                nl = sqrtf(n[0] * n[0] + n[1] * n[1] + n[2] * n[2]);
            }
            for (int k = 0; k < 3; k++) {
                outNormal[k] = n[k] / nl;
                outPos[k] = axis[k] + outNormal[k] * r;
            }
            char msg[96];
            _snprintf(msg, sizeof(msg), "radial: riding a funnel, looking along it (stays in %.0fu)", inside);
            msg[sizeof(msg) - 1] = 0;
            Log(msg);
            return true;
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("radial: riding funnel fault"); }
    return false;
}

// The menu sent the ping's signify (with the point behind the catwalk) just before this draw; the game makes the floor
// mark from it on the server. The corrected point is kept here and put into that signify when it arrives
// (ClientCommand, FixSignify), so the mark - and the script - get the catwalk / bridge point too.
// A move ping on a portal (the portal's entity, no point) put on a bridge before it becomes a plain point ping: its
// entity goes too (-1), so nobody (the script, the server's mark) takes it for "onto the portal".
struct PingFix { bool on; bool portal; float from[3], to[3]; unsigned long at; };
static PingFix g_pingFix = {};
static void __cdecl OwnPing(void* target, const float* pos, const float* normal, int pinger, const char* command, float t) {
    const bool move = command && (strcmp(command, "move_here") == 0 || strcmp(command, "funnel_walk") == 0);
    const bool point = pos && fabsf(pos[0]) < 65536.0f && fabsf(pos[1]) < 65536.0f && fabsf(pos[2]) < 65536.0f;
    const bool viaPortal = move && pos && !point && target && strcmp(command, "move_here") == 0;
    if (move && pos && (point || viaPortal)) {
        float floor[3];
        bool on = false;
        __try { on = PingBodyFloor(pos, floor, viaPortal); } __except (EXCEPTION_EXECUTE_HANDLER) { Log("radial: ping floor trace fault"); on = false; }
        if (on) {
            static const float up[3] = { 0.0f, 0.0f, 1.0f };
            char line[160];
            if (viaPortal)
                _snprintf_s(line, sizeof(line), _TRUNCATE, "move ping icon: on the floor on the ray before the portal at %.1f %.1f %.1f",
                            floor[0], floor[1], floor[2]);
            else
                _snprintf_s(line, sizeof(line), _TRUNCATE, "move ping icon: on the nearest floor on the ray at %.1f %.1f %.1f (the ping went on to %.1f %.1f %.1f)",
                            floor[0], floor[1], floor[2], pos[0], pos[1], pos[2]);
            Log(line);
            g_pingFix.on = true;
            g_pingFix.portal = viaPortal;
            for (int i = 0; i < 3; i++) { g_pingFix.from[i] = pos[i]; g_pingFix.to[i] = floor[i]; }
            g_pingFix.at = GetTickCount();
            g_pingOwn = true;
            ShowPing(nullptr, floor, up, pinger, command, t);
            g_pingOwn = false;
            return;
        }
    }
    g_pingOwn = true;
    ShowPing(target, pos, normal, pinger, command, t);
    g_pingOwn = false;
}

// "signify move_here <ent> <f> x y z nx ny nz" whose point is the one OwnPing moved: the corrected point and an up normal
static void FixSignify(CCommand& a) {
    if (!g_pingFix.on || a.argc < 10 || _stricmp(a.argv[0], "signify") != 0) return;
    if (_stricmp(a.argv[1], "move_here") != 0 && _stricmp(a.argv[1], "funnel_walk") != 0) return;
    if (GetTickCount() - g_pingFix.at > 2000) { g_pingFix.on = false; return; }
    for (int i = 0; i < 3; i++) if (fabsf((float)atof(a.argv[4 + i]) - g_pingFix.from[i]) > 0.5f) return;
    g_pingFix.on = false;
    static char nums[6][32];
    const float vals[6] = { g_pingFix.to[0], g_pingFix.to[1], g_pingFix.to[2], 0.0f, 0.0f, 1.0f };
    for (int i = 0; i < 6; i++) { _snprintf_s(nums[i], sizeof(nums[i]), _TRUNCATE, "%.2f", vals[i]); a.argv[4 + i] = nums[i]; }
    static char noEnt[] = "-1";
    if (g_pingFix.portal) a.argv[2] = noEnt;
    // ArgS() too: "signify" + the rest
    char full[sizeof(a.argSBuffer)]; size_t n = 0;
    for (int i = 0; i < a.argc && n < sizeof(full) - 1; i++) {
        if (i > 0) full[n++] = ' ';
        for (const char* p = a.argv[i]; *p && n < sizeof(full) - 1; p++) full[n++] = *p;
    }
    full[n] = 0;
    memcpy(a.argSBuffer, full, n + 1);
    a.argv0size = (int)strlen(a.argv[0]) + 1;
    Log("signify: move ping point put on the nearest floor on the ray (the floor mark goes there)");
}

static void __cdecl PartnerPing(void* target, const float* pos, const float* normal, int pinger, const char* command, float t) {
    const auto ping = reinterpret_cast<LocalPingFn>(g_localPingFn);
    char one[16];
    if (g_stackStacking && command && strcmp(command, "countdown") == 0) {
        const int n = g_stackWaitPicked >= 1 && g_stackWaitPicked <= 9 ? g_stackWaitPicked : 3;
        _snprintf_s(one, sizeof(one), _TRUNCATE, "countdown_%d", n);
        command = one;
        t = 0.0f;   // now, not lined up
    }
    if (command && strncmp(command, "countdown_", 10) == 0 && command[10] >= '4' && command[10] <= '9' && !command[11]) {
        char* digit = g_countdown3Icon ? g_countdown3Icon + 15 : nullptr;
        const unsigned char n = static_cast<unsigned char>(command[10]), three = '3';
        if (digit && *digit == '3' && HudWrite(digit, &n, 1)) {
            __try { ping(target, pos, normal, pinger, "countdown_3", t); } __except (EXCEPTION_EXECUTE_HANDLER) { Log("radial: countdown ping fault"); }
            HudWrite(digit, &three, 1);
            return;
        }
    }
    ShowPing(target, pos, normal, pinger, command, t);
}

static void __declspec(naked) SkipBeamLoopWhileSampling() {
    __asm {
        xor edi, edi
        cmp dword ptr [g_samplingFunnelWalk], 0
        jne skip_beams
        push eax
        mov eax, dword ptr [g_clientFunnelCount]
        cmp dword ptr [eax], edi
        pop eax
        jmp dword ptr [g_funnelLoopContinue]
    skip_beams:
        jmp dword ptr [g_afterFunnelLoop]
    }
}

// client 0x3C21BF (edi: the portal on the ray, [ebp-8]: its fraction of the ray [ebp-164h] -> [ebp-78h], the trace at
// [ebp-60h]): while sampling a portal's menu go on as if there were no portal, the trace's end cut to the portal
static void __declspec(naked) PortalBranch() {
    __asm {
        test edi, edi
        je no_portal
        cmp dword ptr [g_samplingPortalFunnel], 0
        jne cut_at_portal
        mov ecx, edi
        jmp dword ptr [g_portalBranchContinue]
    cut_at_portal:
        movss xmm0, dword ptr [ebp-8]
        movss xmm1, dword ptr [ebp-78h]
        subss xmm1, dword ptr [ebp-60h]
        mulss xmm1, xmm0
        addss xmm1, dword ptr [ebp-60h]
        movss dword ptr [ebp-54h], xmm1
        movss xmm1, dword ptr [ebp-74h]
        subss xmm1, dword ptr [ebp-5Ch]
        mulss xmm1, xmm0
        addss xmm1, dword ptr [ebp-5Ch]
        movss dword ptr [ebp-50h], xmm1
        movss xmm1, dword ptr [ebp-70h]
        subss xmm1, dword ptr [ebp-58h]
        mulss xmm1, xmm0
        addss xmm1, dword ptr [ebp-58h]
        movss dword ptr [ebp-4Ch], xmm1
    no_portal:
        jmp dword ptr [g_portalBranchNone]
    }
}

static void __declspec(naked) TagFunnelTrace() {
    __asm {
        cmp byte ptr [g_soloActive], 0
        je native_flags
        mov dword ptr [ebp-24h], offset g_funnelContext // trace.surface.name
    native_flags:
        or word ptr [ebp-1Eh], 20h                    // native SURF_NOPORTAL flag
        jmp dword ptr [g_funnelTraceContinue]
    }
}

static void __declspec(naked) SelectFunnelContext() {
    __asm {
        cmp byte ptr [g_soloActive], 0
        je world
        cmp dword ptr [ebp-24h], offset g_funnelContext
        jne world
        lea edx, [ebp-2F8h]                           // native context string buffer
        mov eax, offset g_funnelContext
    copy_char:
        mov cl, byte ptr [eax]
        mov byte ptr [edx], cl
        inc eax
        inc edx
        test cl, cl
        jne copy_char
        jmp dword ptr [g_funnelMenuReady]
    world:
        lea ecx, [ebp-60h]
        push ecx
        call dword ptr [g_isNoPortalSurface]
        jmp dword ptr [g_funnelMenuContinue]
    }
}

struct FunnelPatch {
    SoloSigId sig;
    size_t length;
    unsigned char opcode;
    unsigned target;
};

static const FunnelPatch kFunnelPatches[] = {
    { SIG_FunnelTraceSite, 5, 0xE9, reinterpret_cast<unsigned>(&TagFunnelTrace) },         // or word [ebp-1Eh], 20h
    { SIG_FunnelMenuSite, 9, 0xE9, reinterpret_cast<unsigned>(&SelectFunnelContext) },     // lea ecx,[ebp-60h]; push ecx; call
    { SIG_FunnelLoopSite, 8, 0xE9, reinterpret_cast<unsigned>(&SkipBeamLoopWhileSampling) }, // xor edi,edi; cmp [count],edi
    { SIG_PortalBranchSite, 6, 0xE9, reinterpret_cast<unsigned>(&PortalBranch) },          // test edi,edi; je; mov ecx,edi
    { SIG_RadialSetupSite, 5, 0xE8, reinterpret_cast<unsigned>(&SetupFunnelRadial) },
    { SIG_RadialSignifySite, 5, 0xE8, reinterpret_cast<unsigned>(&SignifyFunnelRadial) },
    { SIG_PartnerPingSite, 5, 0xE8, reinterpret_cast<unsigned>(&PartnerPing) },
    { SIG_OwnPingSite, 5, 0xE8, reinterpret_cast<unsigned>(&OwnPing) },
};
static const int kFunnelPatchCount = sizeof(kFunnelPatches) / sizeof(kFunnelPatches[0]);
static char* g_funnelSites[kFunnelPatchCount];
static unsigned char g_funnelOriginals[kFunnelPatchCount][9];   // the bytes each patch replaced (put back on unload)

static void PatchFunnelMenu() {
    if (g_funnelClient) return;
    char* client = reinterpret_cast<char*>(GetModuleHandleA("client.dll"));
    if (!client) return;
    for (int i = 0; i < kFunnelPatchCount; i++) g_funnelSites[i] = Sig(kFunnelPatches[i].sig);
    char* resolve = Sig(SIG_ResolveRadial);
    char* setup = Sig(SIG_SetupRadial);
    char* signify = Sig(SIG_RadialSignify);
    char* localPing = Sig(SIG_LocalPing);
    char* menuReady = Sig(SIG_FunnelMenuReady);
    char* afterLoop = Sig(SIG_AfterFunnelLoop);
    char* engineLoad = Sig(SIG_QuickInfoEngineLoad);   // mov ecx, [engine client]
    void** engineClient = engineLoad ? *reinterpret_cast<void***>(engineLoad + 2) : nullptr;
    bool ok = resolve && setup && signify && localPing && menuReady && afterLoop && engineClient;
    for (int i = 0; i < kFunnelPatchCount && ok; i++) ok = g_funnelSites[i] != nullptr;
    // the hooked calls go where the hooks forward them
    ok = ok && RelTarget(g_funnelSites[4] + 1) == setup && RelTarget(g_funnelSites[5] + 1) == signify &&
         RelTarget(g_funnelSites[6] + 1) == localPing && RelTarget(g_funnelSites[7] + 1) == localPing;
    if (!ok) {
        Log("radial: client.dll code not found, using native funnel context");
        return;
    }
    char* traceSite = g_funnelSites[0];
    char* menuSite = g_funnelSites[1];
    char* loopSite = g_funnelSites[2];
    char* branchSite = g_funnelSites[3];
    g_resolveRadialFn = resolve;
    g_setupRadialFn = setup;
    g_signifyFn = signify;
    g_localPingFn = localPing;
    g_engineClientPtr = engineClient;
    g_clientFunnelCount = *reinterpret_cast<int**>(loopSite + 4);
    g_clientFunnelList = reinterpret_cast<char***>(SigAbs(SIG_FunnelList));
    g_getLocalPlayerFn = Sig(SIG_GetLocalPlayer);
    g_eyeVectorsFn = Sig(SIG_EyeVectors);
    g_pingMarkFlag = Sig(SIG_PingMarkFlag);
    g_countdown3Icon = Sig(SIG_Countdown3Icon);
    g_lookIconPush = Sig(SIG_LookIconPush);
    g_lookIconName = g_lookIconPush ? *reinterpret_cast<char**>(g_lookIconPush + 1) : nullptr;
    if (!g_lookIconName || IsBadReadPtr(g_lookIconName, 10) || strcmp(g_lookIconName, "icon_look") != 0) g_lookIconPush = nullptr;
    g_funnelTraceContinue = traceSite + 5;
    g_funnelMenuContinue = menuSite + 9;
    g_funnelMenuReady = menuReady;              // native context is ready, continue with world-hit metadata
    g_isNoPortalSurface = RelTarget(menuSite + 5);
    g_funnelLoopContinue = loopSite + 8;
    g_afterFunnelLoop = afterLoop;              // keep the native trace against hard-light bridges
    g_portalBranchContinue = branchSite + 6;
    g_portalBranchNone = branchSite + 4 + static_cast<signed char>(branchSite[3]);
    for (int i = 0; i < kFunnelPatchCount; i++) memcpy(g_funnelOriginals[i], g_funnelSites[i], kFunnelPatches[i].length);
    for (int i = 0; i < kFunnelPatchCount; i++) {
        const FunnelPatch& patch = kFunnelPatches[i];
        char* site = g_funnelSites[i];
        unsigned char code[] = { patch.opcode, 0, 0, 0, 0, 0x90, 0x90, 0x90, 0x90 };
        const unsigned rel = patch.target - reinterpret_cast<unsigned>(site + 5);
        memcpy(code + 1, &rel, sizeof(rel));
        if (!HudWrite(site, code, patch.length)) {
            for (int j = 0; j < i; j++) HudWrite(g_funnelSites[j], g_funnelOriginals[j], kFunnelPatches[j].length);
            Log("radial: could not install funnel context");
            return;
        }
    }
    g_funnelClient = client;
    Log("radial: funnel menu context installed");
}

static void UnpatchFunnelMenu() {
    if (!g_funnelClient) return;
    for (int i = 0; i < kFunnelPatchCount; i++) HudWrite(g_funnelSites[i], g_funnelOriginals[i], kFunnelPatches[i].length);
    g_funnelClient = nullptr;
}

// Most faith plate props are non-solid. Check their visible surface against the native
// ping segment, which already ends at the first solid target or synthetic beam hit.
// The circuit breaker levers (func_door_rotating "...push_button_knob", mp_coop_teambts) are not hit by the native ping
// trace either (it goes on to the wall behind): their box, sent by the script (solo_radial_lever), gets its own menu -
// "Entity.SoloLever", whose ping is "pull the lever" (lever_pull).
static const char kLeverContext[] = "Entity.SoloLever";
// Goo and deadly pits: the trigger_hurt boxes (world-aligned), sent by the script (solo_radial_hazard, solo/bot.nut
// SoloSendHazardTargets). A ping whose ray goes down into one through its top gets "World.SoloHazard", whose wedge
// kills the bot (bot_die) - for when the bot has to die (to respawn, or to drop its portals).
static const char kHazardContext[] = "World.SoloHazard";
// the native ray may stop on the goo's surface, a little over the trigger's top: it may come in this far past its end
static constexpr float kHazardReach = 32.0f;
struct CatapultTarget {
    float origin[3];
    float axes[3][3];
    float mins[3], maxs[3];
    bool lever;
    bool hazard;
    int ent;   // the entity outlined while aimed at: a faith plate, a lever's model (0: none, no outline)
};
static std::vector<CatapultTarget> g_catapultTargets;
// The plate picked by SelectCatapultTarget, handed to the menu like a native trace entity (SelectCatapultContext puts
// it in esi): its EHANDLE goes to the menu (panel +0x234) and the menu's think outlines that entity (client 0x3C50F4 ->
// 0x3C2D90, the glow manager) - the plate's model only, though the box also takes the floor panel around it
static void* g_catapultPickEnt = nullptr;

// client entity by index: the entity list's pointer array (as the client reads a handle: [SIG_EntityList] + idx * 16 + 4),
// checked against the entity's own EHANDLE (IHandleEntity::GetRefEHandle, vtable +8)
static void* ClientEntByIndex(int idx) {
    if (idx <= 0 || idx >= 0x4000) return nullptr;
    char** listPtr = reinterpret_cast<char**>(SigAbs(SIG_EntityList));
    if (!listPtr) return nullptr;
    void* ent = nullptr;
    __try {
        char* list = *listPtr;
        if (!list) return nullptr;
        ent = *reinterpret_cast<void**>(list + idx * 16 + 4);
        if (!ent) return nullptr;
        typedef const unsigned*(__thiscall * RefFn)(void*);
        const unsigned* h = reinterpret_cast<RefFn>((*reinterpret_cast<void***>(ent))[2])(ent);
        if (!h || (*h & 0xFFFF) != static_cast<unsigned>(idx)) return nullptr;
    } __except (EXCEPTION_EXECUTE_HANDLER) { return nullptr; }
    return ent;
}

static float CatapultHit(const CatapultTarget& plate, const float* start, const float* end, float limit) {
    // (a faith plate: the box takes the floor panel it lies in, 192 by 128 - the plate itself is 128 by 64 - with its
    // sides, from a little under the panel up to the plate's visible top just above the origin)
    const float* mins = plate.mins;
    const float* maxs = plate.maxs;
    float enter = 0, leave = limit;
    for (int axis = 0; axis < 3; ++axis) {
        float offset = 0, delta = 0;
        for (int i = 0; i < 3; ++i) {
            offset += (start[i] - plate.origin[i]) * plate.axes[axis][i];
            delta += (end[i] - start[i]) * plate.axes[axis][i];
        }
        if (fabsf(delta) < 0.0001f) {
            if (offset < mins[axis] || offset > maxs[axis]) return FLT_MAX;
            continue;
        }
        const float a = (mins[axis] - offset) / delta;
        const float b = (maxs[axis] - offset) / delta;
        enter = fmaxf(enter, fminf(a, b));
        leave = fminf(leave, fmaxf(a, b));
        if (enter > leave) return FLT_MAX;
    }
    return enter;
}

// The hazard box the ray goes down into through its top, at most kHazardReach past the ray's end: the entry point
static bool HazardHit(const float* ray, float* entry) {
    float d[3], len = 0;
    for (int i = 0; i < 3; ++i) { d[i] = ray[3 + i] - ray[i]; len += d[i] * d[i]; }
    len = sqrtf(len);
    if (len < 1.0f || d[2] >= 0) return false;   // going down only
    float best = FLT_MAX;
    for (const CatapultTarget& box : g_catapultTargets) {
        if (!box.hazard) continue;
        const float t = (box.maxs[2] - ray[2]) / d[2];   // where the ray crosses the box's top
        if (t < 0 || t * len > len + kHazardReach || t >= best) continue;
        const float x = ray[0] + d[0] * t, y = ray[1] + d[1] * t;
        if (x < box.mins[0] || x > box.maxs[0] || y < box.mins[1] || y > box.maxs[1]) continue;
        best = t;
        entry[0] = x; entry[1] = y; entry[2] = box.maxs[2];
    }
    return best != FLT_MAX;
}

// The menu's ping trace (a trace_t at ebp-0x60, so `ray` is its startpos and endpos) hit an entity other than the world:
// CGameTrace::DidHitNonWorldEntity (client SIG_DidHitNonWorld). Its m_pEnt (+0x4C) alone is the world entity on a world hit.
static bool TraceHitNonWorld(const float* trace) {
    typedef bool(__thiscall * DidHitNonWorldFn)(const void*);
    char* fn = Sig(SIG_DidHitNonWorld);
    if (!fn) return false;
    bool hit = false;
    __try { hit = reinterpret_cast<DidHitNonWorldFn>(fn)(trace); } __except (EXCEPTION_EXECUTE_HANDLER) {}
    return hit;
}

// the goo menu's decision, logged when it changes (the menu asks while it opens)
static void HazardMenuLog(const char* why, const float* at, const float* entry) {
    static char last[64] = {};
    if (strncmp(last, why, sizeof(last) - 1) == 0) return;
    strncpy_s(last, why, _TRUNCATE);
    char line[200];
    _snprintf_s(line, sizeof(line), _TRUNCATE, "goo menu: %s (at %.0f %.0f %.0f, goo top %.0f %.0f %.0f)", why, at[0], at[1], at[2], entry[0], entry[1], entry[2]);
    Log(line);
}

static bool __cdecl SelectCatapultTarget(const float* ray, char* context, float* pos, float* normal) {
    const CatapultTarget* best = nullptr;
    float nearest = 1.0f;
    for (const CatapultTarget& plate : g_catapultTargets) {
        if (plate.hazard) continue;
        const float hit = CatapultHit(plate, ray, ray + 3, nearest);
        if (hit <= nearest) { nearest = hit; best = &plate; }
    }
    g_catapultPickEnt = nullptr;
    if (!best) {
        // goo / a deadly pit - not when the native trace hit an entity (a cube floating over it keeps its own menu)
        if (!HazardHit(ray, pos)) return false;
        // an entity the native trace hit keeps its own menu (a cube floating on the goo) - unless it lies deep under the
        // hazard's top, past where the ray went into it (the hub's void: the ping met a structure ~1000u under the void's
        // hurt box and got the move menu)
        if (TraceHitNonWorld(ray) && ray[5] > pos[2] - 48.0f) { HazardMenuLog("no: the ping hit an entity at the goo's top", ray + 3, pos); return false; }
        // a grating (or a catwalk / window ledge) over the goo that the native ping ray went through: a body stands on it,
        // so the ping keeps its own (move) menu (mp_coop_start's goo room: the grating 23u over the goo took the goo's
        // menu). The same body trace as a move ping's (PingBodyFloor), aimed a little past the goo's top.
        float d[3], len = 0;
        for (int i = 0; i < 3; ++i) { d[i] = ray[3 + i] - ray[i]; len += d[i] * d[i]; }
        len = sqrtf(len);
        if (len > 1.0f) {
            float aim[3], floor[3];
            for (int i = 0; i < 3; ++i) aim[i] = pos[i] + d[i] / len * 64.0f;
            bool stand = false;
            __try { stand = PingBodyFloor(aim, floor, false); } __except (EXCEPTION_EXECUTE_HANDLER) { stand = false; }
            if (stand && floor[2] > pos[2] + 1.0f) { HazardMenuLog("no: a standing surface over the goo", floor, pos); return false; }
        }
        HazardMenuLog("yes", ray + 3, pos);
        memcpy(context, kHazardContext, sizeof(kHazardContext));
        normal[0] = 0; normal[1] = 0; normal[2] = 1;
        return true;
    }
    if (best->lever) {
        // the ping goes on the box's centre, facing the human
        memcpy(context, kLeverContext, sizeof(kLeverContext));
        float d[3], len = 0;
        memcpy(pos, best->origin, sizeof(best->origin));
        for (int axis = 0; axis < 3; ++axis) {
            const float local = (best->mins[axis] + best->maxs[axis]) * 0.5f;
            for (int k = 0; k < 3; ++k) pos[k] += best->axes[axis][k] * local;
        }
        for (int i = 0; i < 3; ++i) { d[i] = ray[i] - ray[3 + i]; len += d[i] * d[i]; }
        len = sqrtf(len);
        for (int i = 0; i < 3; ++i) normal[i] = len > 0.001f ? d[i] / len : 0.0f;
        g_catapultPickEnt = ClientEntByIndex(best->ent);   // the lever model, outlined (null: no outline)
        return true;
    }
    memcpy(context, kCatapultContext, sizeof(kCatapultContext));
    memcpy(pos, best->origin, sizeof(best->origin));
    memcpy(normal, best->axes[2], sizeof(best->axes[2]));
    g_catapultPickEnt = ClientEntByIndex(best->ent);   // (null: out of the client's view - the menu without the outline)
    return true;
}

// SIG_CatapultMenuSite: cmp dword ptr [ebp-14h], 0; je <world hit> (10 bytes)
static unsigned char g_catapultMenuOriginal[10];
static char* g_catapultMenuSite = nullptr;
static char* g_catapultEntityContinue = nullptr;
static char* g_catapultWorldContinue = nullptr;
static char* g_catapultMenuReady = nullptr;

static void __declspec(naked) SelectCatapultContext() {
    __asm {
        cmp byte ptr [g_soloActive], 0
        je native_context
        cmp dword ptr [ebx+0Ch], 0                    // command menu only
        jne native_context
        cmp dword ptr [g_samplingFunnelWalk], 0
        jne native_context
        cmp dword ptr [ebp-24h], offset g_funnelContext
        je native_context
        lea eax, [ebp-84h]                           // menu normal
        push eax
        lea eax, [ebp-6Ch]                           // menu position
        push eax
        lea eax, [ebp-2F8h]                          // menu context
        push eax
        lea eax, [ebp-60h]                           // trace start and end positions
        push eax
        call SelectCatapultTarget
        add esp, 16
        test al, al
        je native_context
        mov esi, dword ptr [g_catapultPickEnt]       // the plate's entity (outlined), or none; its origin is sent
        jmp dword ptr [g_catapultMenuReady]
    native_context:
        cmp dword ptr [ebp-14h], 0                    // native trace entity check
        je world_hit
        jmp dword ptr [g_catapultEntityContinue]
    world_hit:
        jmp dword ptr [g_catapultWorldContinue]
    }
}

static void PatchCatapultMenu() {
    if (g_catapultMenuSite) return;
    if (!GetModuleHandleA("client.dll")) return;
    char* site = Sig(SIG_CatapultMenuSite);
    char* ready = Sig(SIG_CatapultMenuReady);
    if (!site || !ready) {
        Log("radial: client.dll code not found, catapult menu unavailable");
        return;
    }
    memcpy(g_catapultMenuOriginal, site, sizeof(g_catapultMenuOriginal));
    g_catapultEntityContinue = site + sizeof(g_catapultMenuOriginal);
    g_catapultWorldContinue = RelTarget(site + 6);   // the je's target
    g_catapultMenuReady = ready;
    unsigned char patch[] = { 0xE9, 0, 0, 0, 0, 0x90, 0x90, 0x90, 0x90, 0x90 };
    const unsigned rel = reinterpret_cast<unsigned>(&SelectCatapultContext) - reinterpret_cast<unsigned>(site + 5);
    memcpy(patch + 1, &rel, sizeof(rel));
    if (HudWrite(site, patch, sizeof(patch))) {
        g_catapultMenuSite = site;
        Log("radial: catapult menu context installed");
    }
}

static void UnpatchCatapultMenu() {
    if (!g_catapultMenuSite) return;
    HudWrite(g_catapultMenuSite, g_catapultMenuOriginal, sizeof(g_catapultMenuOriginal));
    g_catapultMenuSite = nullptr;
    g_catapultTargets.clear();
}

// The chat's "<old> changed name to <new>" line (CBaseHudChat, "#game_player_changed_name", SIG_ChatNameLine): the mod
// renames the second player every map (chat.nut: split -> the bot's chat name), so the line is never printed - the
// ChatPrintf call (cdecl, the caller pops its arguments) becomes two NOPs. (cl_chatfilters' name-change bit did not
// hide it.) Only while solo play is on: in an ordinary co-op game a name change is the other player's and is shown.
static char* g_nameMsgSite = nullptr;   // the call's 2 bytes while NOPed
static bool g_nameMsgLogged = false;
static const unsigned char kNameMsgCall[] = { 0xFF, 0xD0 };   // call eax
static void NameMsgPatch() {
    if (g_nameMsgSite) return;
    char* client = reinterpret_cast<char*>(GetModuleHandleA("client.dll"));
    if (!client) return;
    char* at = Sig(SIG_ChatNameLine);
    const unsigned char want[] = { 0x6A, 0x02, 0x57, 0xFF, 0xD0, 0x83, 0xC4, 0x10 };   // push 2; push edi; call eax; add esp, 10h
    const unsigned char nops[] = { 0x90, 0x90 };
    const bool log = !g_nameMsgLogged;
    g_nameMsgLogged = true;
    if (!at || !HudBytes(at, want, sizeof(want))) { if (log) Log("name change line: client.dll code not found, not hidden"); return; }
    if (HudWrite(at + 3, nops, sizeof(nops))) { g_nameMsgSite = at + 3; if (log) Log("name change line: hidden"); }
    else if (log) Log("name change line: patch write failed");
}
static void NameMsgUnpatch() {
    if (!g_nameMsgSite) return;
    if (HudWrite(g_nameMsgSite, kNameMsgCall, sizeof(kNameMsgCall))) g_nameMsgSite = nullptr;
}

// The ping menu's wedges (scripts/radialmenu_solo.txt: the portal wedge split in two, "follow" on the countdown wedge,
// the bot's own commands). client.dll reads scripts/RadialMenu.txt once, when the menus are made at start-up, into one
// global KeyValues all slots share; SIG_RadialMenuReload frees it and loads the file again (the game's own reload, also
// run on opening a menu while a debug convar is on). Its first "push offset <path>" is pointed at our file and the
// reload run while solo play is on, and put back and run again when it ends: an ordinary co-op game (and a friend's
// game, which never loads ours) keeps the game's own wedges.
static const char kRadialSoloFile[] = "scripts/radialmenu_solo.txt";
static char* g_radialPathImm = nullptr;   // the push's imm32, once checked
static unsigned g_radialPathOrig = 0;
static bool g_radialSolo = false;
static bool RadialReloadRun() {
    __try { reinterpret_cast<void(__cdecl*)()>(Sig(SIG_RadialMenuReload))(); return true; }
    __except (EXCEPTION_EXECUTE_HANDLER) { Log("radial: menu file reload faulted"); return false; }
}
// (reload false: the plugin unloading, the game may be on its way out - only the path is put back)
static void RadialFileSolo(bool on, bool reload = true) {
    if (on == g_radialSolo) return;
    if (!g_radialPathImm) {
        static bool looked = false;
        if (looked) return;
        looked = true;
        char* fn = Sig(SIG_RadialMenuReload);
        char* imm = fn ? fn + 0x13 : nullptr;   // 68 <imm32> right after the old KeyValues' delete
        const char* path = imm ? *reinterpret_cast<const char**>(imm) : nullptr;
        if (!path || IsBadReadPtr(path, 24) || _stricmp(path, "scripts/RadialMenu.txt") != 0) {
            Log("radial: menu file reload not found - the game's own ping menu stays (no bot wedges)");
            return;
        }
        g_radialPathImm = imm;
        g_radialPathOrig = *reinterpret_cast<unsigned*>(imm);
    }
    const unsigned want = on ? static_cast<unsigned>(reinterpret_cast<size_t>(kRadialSoloFile)) : g_radialPathOrig;
    if (!HudWrite(g_radialPathImm, reinterpret_cast<const unsigned char*>(&want), 4)) { Log("radial: menu file patch failed"); return; }
    g_radialSolo = on;
    if (reload && RadialReloadRun()) Log(on ? "radial: ping menu reads scripts/radialmenu_solo.txt" : "radial: ping menu back to the game's scripts/RadialMenu.txt");
}

static void QuickInfoPatch();
// the patched sites (set once patched) and the bytes they had
static char* g_hudChallengeSite = nullptr;
static char* g_hudCountSite = nullptr;
static char* g_hudLeaderSite = nullptr;
static unsigned char g_hudChallengeOrig[6], g_hudCountOrig[5], g_hudLeaderOrig[6];
static bool HudPatch() {
    if (g_hudState) return g_hudState > 0;
    g_hudState = -1;
    g_client = reinterpret_cast<char*>(GetModuleHandleA("client.dll"));
    if (!g_client) { Log("hud: client.dll missing"); return false; }
    char* a = Sig(SIG_IsChallengeMap);       // push ebp; mov ebp, esp; sub esp, 8 ...
    char* b = Sig(SIG_HudCountRules);        // mov eax, [g_pGameRules]; test eax, eax; je; mov eax, [eax+70h]
    char* c = Sig(SIG_HudLeaderboardJump);   // OnThink: je over the challenge level start/end block (it opened the leaderboard)
    if (!a || !b || !c) { Log("hud: client.dll code not found, challenge HUD not used"); return false; }
    memcpy(g_hudChallengeOrig, a, sizeof(g_hudChallengeOrig));
    memcpy(g_hudCountOrig, b, sizeof(g_hudCountOrig));
    memcpy(g_hudLeaderOrig, c, sizeof(g_hudLeaderOrig));
    unsigned char a1[6] = { 0xA0, 0, 0, 0, 0, 0xC3 };   // mov al, [g_hudShow]; ret
    *reinterpret_cast<unsigned*>(a1 + 1) = (unsigned)(size_t)&g_hudShow;
    unsigned char b1[5] = { 0xA1, 0, 0, 0, 0 };         // mov eax, [g_fakeRulesPtr]
    *reinterpret_cast<unsigned*>(b1 + 1) = (unsigned)(size_t)&g_fakeRulesPtr;
    unsigned char c1[6] = { 0xE9, 0, 0, 0, 0, 0x90 };   // je -> jmp (same target: the jmp is one byte shorter)
    *reinterpret_cast<int*>(c1 + 1) = *reinterpret_cast<int*>(c + 2) + 1;
    if (!HudWrite(c, c1, sizeof(c1)) || !HudWrite(b, b1, sizeof(b1)) || !HudWrite(a, a1, sizeof(a1))) { Log("hud: patch write failed"); return false; }
    g_hudChallengeSite = a;
    g_hudCountSite = b;
    g_hudLeaderSite = c;
    g_hudState = 1;
    Log("hud: challenge HUD patched");
    QuickInfoPatch();
    return true;
}
// The partner picture (PIP) draws the bot's portal reticle: CHUDQuickInfo::Paint (portal/hud_quickinfo.cpp) gets the
// slot's player at SIG_QuickInfoPlayerTest (test edi, edi / je exit). That spot jumps to a stub that also leaves when the
// active splitscreen slot (engine client vtable +0x1FC, as the function itself asks it: SIG_QuickInfoEngineLoad) is 1 -
// the bot's view.
static unsigned char* g_qiStub = nullptr;
static bool g_qiPatched = false;
static char* g_qiSite = nullptr;
static unsigned char g_qiOrig[8];
// The plugin's own code stubs (trampolines): allocated writable, filled, then made execute-only-read (never writable and
// executable at once, which virus scanners flag); ExecOpen makes one writable again for a rewrite.
static unsigned char* ExecAlloc(size_t n) {
    return static_cast<unsigned char*>(VirtualAlloc(nullptr, n, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE));
}
static void ExecOpen(void* p, size_t n) { DWORD old; VirtualProtect(p, n, PAGE_READWRITE, &old); }
static void ExecSeal(void* p, size_t n) {
    DWORD old;
    VirtualProtect(p, n, PAGE_EXECUTE_READ, &old);
    FlushInstructionCache(GetCurrentProcess(), p, n);
}
static void QuickInfoPatch() {
    if (g_qiPatched || !g_client) return;
    char* at = Sig(SIG_QuickInfoPlayerTest);
    char* engLoad = Sig(SIG_QuickInfoEngineLoad);
    if (!at || !engLoad) { Log("hud: quickinfo code not found - bot reticle stays"); return; }
    unsigned char eng[6];   // mov ecx, [engine client]
    memcpy(eng, engLoad, sizeof(eng));
    if (!g_qiStub) g_qiStub = ExecAlloc(64);
    if (!g_qiStub) return;
    ExecOpen(g_qiStub, 64);
    memcpy(g_qiOrig, at, sizeof(g_qiOrig));
    unsigned exitVa = (unsigned)(size_t)RelTarget(at + 4), backVa = (unsigned)(size_t)(at + 8);
    unsigned char* q = g_qiStub;
    auto rel = [](unsigned char* from, unsigned to, int len) { return (int)(to - ((unsigned)(size_t)from + len)); };
    q[0] = 0x85; q[1] = 0xFF;                                             // test edi, edi
    q[2] = 0x0F; q[3] = 0x84; *reinterpret_cast<int*>(q + 4) = rel(q + 2, exitVa, 6);   // je exit
    memcpy(q + 8, eng, 6);                                                // mov ecx, [engine client]
    q[14] = 0x8B; q[15] = 0x01;                                           // mov eax, [ecx]
    q[16] = 0xFF; q[17] = 0x90; *reinterpret_cast<unsigned*>(q + 18) = 0x1FC;   // call [eax+0x1FC]
    q[22] = 0x83; q[23] = 0xF8; q[24] = 0x01;                             // cmp eax, 1
    q[25] = 0x0F; q[26] = 0x84; *reinterpret_cast<int*>(q + 27) = rel(q + 25, exitVa, 6);   // je exit
    q[31] = 0xE9; *reinterpret_cast<int*>(q + 32) = rel(q + 31, backVa, 5);              // jmp back
    ExecSeal(g_qiStub, 64);
    unsigned char jmp[8] = { 0xE9, 0, 0, 0, 0, 0x90, 0x90, 0x90 };
    *reinterpret_cast<int*>(jmp + 1) = (int)((unsigned)(size_t)g_qiStub - ((unsigned)(size_t)at + 5));
    if (HudWrite(at, jmp, sizeof(jmp))) { g_qiPatched = true; g_qiSite = at; Log("hud: bot view's portal reticle hidden"); }
}
static void QuickInfoUnpatch() {
    if (!g_qiPatched || !g_qiSite) return;
    if (HudWrite(g_qiSite, g_qiOrig, sizeof(g_qiOrig))) g_qiPatched = false;
}
// Off again outside co-op (the patches stay in client.dll for the whole session: single-player challenge mode after a
// co-op session showed nothing - IsChallengeMap answered our flag, 0 there - and never opened its leaderboard)
static void HudUnpatch() {
    if (g_hudState != 1 || !g_client) { if (g_hudState < 0) g_hudState = 0; return; }
    bool ok = HudWrite(g_hudChallengeSite, g_hudChallengeOrig, sizeof(g_hudChallengeOrig)) &&
              HudWrite(g_hudCountSite, g_hudCountOrig, sizeof(g_hudCountOrig)) &&
              HudWrite(g_hudLeaderSite, g_hudLeaderOrig, sizeof(g_hudLeaderOrig));
    QuickInfoUnpatch();
    g_hudState = 0;   // (patched again by the next solo_hud, on a co-op map)
    Log(ok ? "hud: challenge HUD patches undone (not a co-op map)" : "hud: undoing the patches FAILED");
}
// CHud for the local slot (SIG_GetHud, cdecl) -> FindElement (SIG_FindHudElement, thiscall) -> CHUDChallengeStats
static char* HudElem() {
    typedef char*(__cdecl * GetHudFn)(int);
    typedef char*(__thiscall * FindFn)(void*, const char*);
    char* getHud = Sig(SIG_GetHud);
    char* findElement = Sig(SIG_FindHudElement);
    if (!g_client || !getHud || !findElement) return nullptr;
    __try {
        char* hud = reinterpret_cast<GetHudFn>(getHud)(-1);
        return hud ? reinterpret_cast<FindFn>(findElement)(hud, "CHUDChallengeStats") : nullptr;
    } __except (EXCEPTION_EXECUTE_HANDLER) { return nullptr; }
}
// vgui::Label::SetText(const char*) = vtable +0x2E0 (UTF-8 text)
static void HudLabel(char* elem, int off, const char* text) {
    __try {
        void* lbl = *reinterpret_cast<void**>(elem + off);
        if (!lbl) return;
        typedef void(__thiscall * SetTextFn)(void*, const char*);
        reinterpret_cast<SetTextFn>((*reinterpret_cast<void***>(lbl))[0x2E0 / 4])(lbl, text);
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("hud: label fault"); }
}
static bool g_stackOn = false;    // the action stack box is up (the element then draws even where the counter is off)
static bool g_counterOn = true;   // the swap counter should show (solo_hud)
static void CounterVisible(bool on);
static void BadgeSet(bool show, int swaps);
static bool HudSet(int show, int swaps, int g, int s, int b) {
    if (!HudPatch()) return false;
    g_fakeRules[0x70 / 4] = swaps;
    g_counterOn = show != 0;
    g_hudShow = (show || g_stackOn) ? 1 : 0;
    // (every time: the .res default is single-player's stock two-row box, and the HUD is rebuilt per map load)
    CounterVisible(g_counterOn);
    BadgeSet(g_counterOn, swaps);
    if (!show) return true;
    char* e = HudElem();
    if (!e) { Log("hud: CHUDChallengeStats not found"); return false; }
    HudLabel(e, 0x1C8, "#Solo_Swaps");   // 스왑: / Swaps: (like Portal 2's own challenge box; tools/lang.py)
    (void)g; (void)s; (void)b;   // (the time row, where the medal targets once went, is hidden in co-op)
    return true;
}

// ---- action stack HUD (lower left): icons on the challenge-stats element ----
// mod/vpk/resource/ui/hud_challenge_stats_panel.res holds every picture the stack box can show (tools/stackhud.py);
// they start hidden and are switched on by name through vgui's IPanel (VGUI_Panel009, vgui2.dll; VPanelWrapper
// vtable: 14 SetVisible, 15 IsVisible, 17 GetChildCount, 18 GetChild, 20 GetParent, 36 GetName - each forwards to
// VPanel, checked in the disassembly). The element's VPANEL is found under the client root
// (VEngineVGui001 slot 1 GetPanel(PANEL_CLIENTDLL = 2)) by name.
//   solo_stackhud <box on 0|1> <name>=<0|1> ...   (a name ending in '*' matches every child starting with it)
static void* g_ipanel = nullptr;
static void* g_enginevgui = nullptr;
typedef unsigned int VPANEL;
static bool IPanelOk() {
    if (g_ipanel) return true;
    HMODULE vg = GetModuleHandleA("vgui2.dll");
    CreateInterfaceFn ci = vg ? (CreateInterfaceFn)GetProcAddress(vg, "CreateInterface") : nullptr;
    g_ipanel = ci ? ci("VGUI_Panel009", nullptr) : nullptr;
    return g_ipanel != nullptr && g_enginevgui != nullptr;
}
template <typename R, typename... A> static R IPanelCall(int idx, A... a) {
    typedef R(__thiscall * Fn)(void*, A...);
    return reinterpret_cast<Fn>((*reinterpret_cast<void***>(g_ipanel))[idx])(g_ipanel, a...);
}
// (vtable checked in vgui2.dll: 0 the destructor, 1 Init, 2 SetPos, 3 GetPos, 4 SetSize, 5 GetSize - the 3-argument
// slots 2-7 in the SDK's IPanel order, 8 SetZPos, 9 GetZPos, 11-13 the 5-argument clip/inset ones, 14 SetVisible)
static void PanelSetPos(VPANEL p, int x, int y) { IPanelCall<void>(2, p, x, y); }
static void PanelGetPos(VPANEL p, int& x, int& y) { IPanelCall<void, VPANEL, int&, int&>(3, p, x, y); }
static void PanelGetSize(VPANEL p, int& w, int& h) { IPanelCall<void, VPANEL, int&, int&>(5, p, w, h); }
static int PanelChildCount(VPANEL p) { return IPanelCall<int>(17, p); }
static VPANEL PanelChild(VPANEL p, int i) { return IPanelCall<VPANEL>(18, p, i); }
static const char* PanelName(VPANEL p) { return IPanelCall<const char*>(36, p); }
static void PanelSetVisible(VPANEL p, bool v) { IPanelCall<void>(14, p, v); }
static VPANEL ClientRoot() {
    typedef VPANEL(__thiscall * Fn)(void*, int);
    return reinterpret_cast<Fn>((*reinterpret_cast<void***>(g_enginevgui))[1])(g_enginevgui, 2);
}

// Options > Play Solo: a message from one of the page's controls (BtnEditBindings, DrpSolo_<key>) shows that control's
// description labels (LblSoloTitle_/LblSoloDesc_<control>, SoloOptionsRes) and hides the others. Only the page has those
// labels: the game's own keyboard/mouse page (also a BtnEditBindings) is left alone.
static void SoloOptionsDescribe(VPANEL from) {
    if (!IPanelOk()) return;
    __try {
        const char* n = PanelName(from);
        if (!n || (strcmp(n, "BtnEditBindings") != 0 && strcmp(n, "BtnSoloReset") != 0 && strncmp(n, "DrpSolo_", 8) != 0 && strncmp(n, "BtnSoloGuide_", 13) != 0)) return;
        VPANEL frame = IPanelCall<VPANEL>(20, from);   // GetParent
        if (!frame) return;
        const int c = PanelChildCount(frame);
        for (int i = 0; i < c; i++) {
            VPANEL ch = PanelChild(frame, i);
            const char* cn = PanelName(ch);
            if (!cn) continue;
            const char* suffix = strncmp(cn, "LblSoloTitle_", 13) == 0 ? cn + 13 : strncmp(cn, "LblSoloDesc_", 12) == 0 ? cn + 12 : nullptr;
            if (suffix) PanelSetVisible(ch, strcmp(suffix, n) == 0);
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {}
}
// depth-first search by name (the HUD elements sit a few levels below the client root)
static VPANEL FindPanel(VPANEL p, const char* name, int depth) {
    const char* n = PanelName(p);
    if (n && strcmp(n, name) == 0) return p;
    if (depth <= 0) return 0;
    int c = PanelChildCount(p);
    for (int i = 0; i < c && i < 400; i++) { VPANEL r = FindPanel(PanelChild(p, i), name, depth - 1); if (r) return r; }
    return 0;
}

#include "solo_report_upload.h"

// ---- bug report window (F8) ----
// F8 opens the report window at once: the pause menu (gameui_activate), then its keyboard/mouse dialog on
// resource/solo/solo_report.res (InGameMainMenu's OnCommand "KeyboardMouse", as the Guide page opens it; PatchKbmTitle
// swaps the .res). Page 1: a button for each of the last maps (g_reportMaps); one closes the dialog and opens it again
// on page 2, a vgui TextEntry (TxtSoloReport) for the player's own words and Save. Only Save writes anything
// (sends it: ReportNoticeFrame); the dialog's Done / Esc leave without a report.
// vtables (client.dll, checked in the disassembly):
//   vgui::Panel::OnCommand(const char*) = +0x110 (InGameMainMenu: its OnKeyCodePressed calls it with "ReturnToGame");
//   InGameMainMenu +0x220 the active control (a button: its "KeyboardMouse" branch calls it, no null check)
//   vgui::TextEntry: +0x2DC SetText(const char*), +0x2E0 SetText(const wchar_t*), +0x2E4 GetText(wchar_t*, int bytes),
//   +0x2E8 GetText(char*, int bytes) (OnCreateDragData calls it with a 256-byte buffer), +0x388
//   SetMultiline, +0x390 SetVerticalScrollbar, +0x394 SetCatchEnterKey, +0x3B0 SetWrap (the bool setters after
//   SetDisabledBgColor in the SDK's order; InsertChar and RecalculateLineBreaks read the multiline flag), +0x370 SetFont
//   (stores +0x1D8, which ApplySchemeSettings fills with the scheme's "Default" only while it is 0)
//   vgui::Label::GetFont() = +0x314 (its TextImage's)
//   KeyboardMouse::OnCommand("Back") closes the dialog (back to the pause menu)
//   IPanel (VGUI_Panel009): 15 IsVisible, 48 RequestFocus(VPANEL, int), 55 GetPanel(VPANEL, module), 66 GetModuleName
static void DumpPanels(VPANEL p, int depth, int maxDepth);
static void ReportImeHook();
static int g_reportDialogStep = 0;
static int g_reportPage = 1;          // 1 the maps, 2 the note
static int g_reportCloseStep = 0;     // closing: 1 the dialog, 2 the pause menu (ReportCloseFrame)
static DWORD g_reportCloseAt = 0;
static DWORD g_reportDialogAt = 0;
static DWORD g_reportCmdAt = 0;       // the window's last button (one press can pass the hook more than once)
static bool g_reportNoDesktop = false;   // tests (solo_report_ui testdir): the file goes to the game folder

// The file goes where a player finds it: the Desktop (the shell's own folder, also when it is redirected, e.g. to
// OneDrive), one per Save with the time in its name; the game folder if there is no Desktop. Wide paths: a user name
// need not be ASCII.
static std::wstring ReportDesktopFile(const SYSTEMTIME& t, bool& onDesktop) {
    char name[96];
    _snprintf_s(name, sizeof(name), _TRUNCATE, "Portal 2 Alone bug report %04d-%02d-%02d %02d-%02d-%02d.txt",
        t.wYear, t.wMonth, t.wDay, t.wHour, t.wMinute, t.wSecond);
    wchar_t dir[MAX_PATH] = {0};
    onDesktop = !g_reportNoDesktop &&
        SUCCEEDED(SHGetFolderPathW(nullptr, CSIDL_DESKTOPDIRECTORY, nullptr, SHGFP_TYPE_CURRENT, dir)) && dir[0];
    if (!onDesktop) {
        char game[kPathU8];
        GameDirFile("x", game, sizeof(game));
        char* sl = strrchr(game, '\\');
        if (sl) *sl = 0;
        MultiByteToWideChar(CP_UTF8, 0, game, -1, dir, MAX_PATH);
    }
    wchar_t wname[96];
    MultiByteToWideChar(CP_ACP, 0, name, -1, wname, 96);
    return std::wstring(dir) + L"\\" + wname;
}

// The report: the picked map's lines with the player's note at the top ("" with no map). Save sends it to the report
// server (solo_report_upload.h) and keeps a copy as portal2/solo_report.txt; it goes on the Desktop only when sending
// fails (ReportSaveDesktop), so the player still has it.
static SYSTEMTIME g_reportTime;       // when the report was built: the Desktop file's name
static std::string ReportBuild(const std::string& note) {
    if (g_reportMaps.empty()) { Log("report: no map to save"); return std::string(); }
    const int pick = g_reportPick >= 0 && g_reportPick < (int)g_reportMaps.size() ? g_reportPick : 0;
    const ReportMap& m = g_reportMaps[pick];
    SYSTEMTIME& t = g_reportTime;
    GetLocalTime(&t);
    char buf[256];
    _snprintf_s(buf, sizeof(buf), _TRUNCATE, "Portal 2 Alone bug report - %04d-%02d-%02d %02d:%02d:%02d\nMap: %s%s\n",
        t.wYear, t.wMonth, t.wDay, t.wHour, t.wMinute, t.wSecond, m.map.c_str(), pick == 0 ? "" : " (not the map F8 was pressed on)");
    std::string out = buf;
    // the build the scripts told (solo_build; a map's own build is its "[SOLO] build" line) and the plugin's compile date
    _snprintf_s(buf, sizeof(buf), _TRUNCATE, "Build: %d (plugin built %s)\n", g_soloBuild, ReportPluginDate().c_str());
    out += buf;
    out += "Only the mod's own log lines and script errors from that map are in this file.\n";
    if (pick == 0 && !g_reportFound) out += "(the state dump's end line was not in the log yet - it may be cut short)\n";
    out += "\n";
    std::string clean;
    for (char c : note) if (c != '\r') clean += c;
    if (!clean.empty()) out += "Player's note\n-------------\n" + clean + "\n-------------\n\n";
    for (const std::string& l : m.lines) { out += l; out += '\n'; }

    char path[kPathU8];
    GameDirFile("solo_report.txt", path, sizeof(path));
    FILE* f = nullptr;
    if ((f = FileOpenU8(path, "wb")) != nullptr) { fwrite(out.data(), 1, out.size(), f); fclose(f); }
    char msg[200];
    _snprintf_s(msg, sizeof(msg), _TRUNCATE, "report: built - map %s, %d lines, note %d bytes, %d bytes in all",
        m.map.c_str(), (int)m.lines.size(), (int)clean.size(), (int)out.size());
    Log(msg);
    return out;
}
// the report as sent: past the server's limit, lines are dropped from the front of the map's lines (the state dump at
// the end matters most); the saved files keep all of it
static std::string ReportForSending(const std::string& out) {
    if (out.size() <= SOLO_REPORT_SEND_MAX) return out;
    // the header and note end at the first blank line after "Player's note" (or the first blank line)
    size_t head = out.find("\n-------------\n\n");
    if (head != std::string::npos) head += 16;
    else { head = out.find("\n\n"); head = head != std::string::npos ? head + 2 : 0; }
    if (head > SOLO_REPORT_SEND_MAX / 2) head = 0;
    const size_t keep = SOLO_REPORT_SEND_MAX - head - 64;
    size_t cut = out.size() - keep;
    const size_t nl = out.find('\n', cut);
    if (nl != std::string::npos) cut = nl + 1;
    char note[64];
    _snprintf_s(note, sizeof(note), _TRUNCATE, "(%d KB of earlier lines cut to fit)\n", (int)((cut - head) / 1024));
    Log("report: too big to send whole - the earliest lines cut");
    return out.substr(0, head) + note + out.substr(cut);
}
// 1 saved on the Desktop, 3 saved in the game folder (no Desktop), 2 saved nowhere (g_noticeResult's values)
static int ReportSaveDesktop(const std::string& out) {
    bool onDesktop = false;
    const std::wstring file = ReportDesktopFile(g_reportTime, onDesktop);
    HANDLE h = CreateFileW(file.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    DWORD wrote = 0;
    const bool ok = h != INVALID_HANDLE_VALUE && WriteFile(h, out.data(), (DWORD)out.size(), &wrote, nullptr) && wrote == out.size();
    if (h != INVALID_HANDLE_VALUE) CloseHandle(h);
    Log(ok ? (onDesktop ? "report: saved on the Desktop" : "report: saved in the game folder") : "report: saved NOWHERE (could not write)");
    return !ok ? 2 : onDesktop ? 1 : 3;
}

// the label on a map's button: "Course 1 - 3   mp_coop_laser_2"
static std::string ReportMapLabel(const std::string& map) {
    static const char* kCourses[6][9] = {
        { "mp_coop_doors", "mp_coop_race_2", "mp_coop_laser_2", "mp_coop_rat_maze", "mp_coop_laser_crusher", "mp_coop_teambts" },
        { "mp_coop_fling_3", "mp_coop_infinifling_train", "mp_coop_come_along", "mp_coop_fling_1", "mp_coop_catapult_1",
          "mp_coop_multifling_1", "mp_coop_fling_crushers", "mp_coop_fan" },
        { "mp_coop_wall_intro", "mp_coop_wall_2", "mp_coop_catapult_wall_intro", "mp_coop_wall_block", "mp_coop_catapult_2",
          "mp_coop_turret_walls", "mp_coop_turret_ball", "mp_coop_wall_5" },
        { "mp_coop_tbeam_redirect", "mp_coop_tbeam_drill", "mp_coop_tbeam_catch_grind_1", "mp_coop_tbeam_laser_1",
          "mp_coop_tbeam_polarity", "mp_coop_tbeam_polarity2", "mp_coop_tbeam_polarity3", "mp_coop_tbeam_maze", "mp_coop_tbeam_end" },
        { "mp_coop_paint_come_along", "mp_coop_paint_redirect", "mp_coop_paint_bridge", "mp_coop_paint_walljumps",
          "mp_coop_paint_speed_fling", "mp_coop_paint_red_racer", "mp_coop_paint_speed_catch", "mp_coop_paint_longjump_intro" },
        { "mp_coop_separation_1", "mp_coop_tripleaxis", "mp_coop_catapult_catch", "mp_coop_2paints_1bridge",
          "mp_coop_paint_conversion", "mp_coop_bridge_catch", "mp_coop_laser_tbeam", "mp_coop_paint_rat_maze", "mp_coop_paint_crazy_box" } };
    char buf[160];
    for (int c = 0; c < 6; c++)
        for (int i = 0; i < 9 && kCourses[c][i]; i++)
            if (map == kCourses[c][i]) {
                _snprintf_s(buf, sizeof(buf), _TRUNCATE, g_langEn ? "Course %d - %d   %s" : "\xEC\xBD\x94\xEC\x8A\xA4 %d - %d   %s",
                    c + 1, i + 1, map.c_str());
                return buf;
            }
    if (map == "mp_coop_lobby_3") return std::string(g_langEn ? "Hub" : "\xED\x97\x88\xEB\xB8\x8C") + "   " + map;
    if (map == "mp_coop_start") return std::string(g_langEn ? "Calibration" : "\xEB\xB3\xB4\xEC\xA0\x95 \xEC\xBD\x94\xEC\x8A\xA4") + "   " + map;
    // a Workshop map: "workshop\<file>\<name>" -> "Workshop   <name>   <file>" (the file number finds it on the Workshop)
    if (_strnicmp(map.c_str(), "workshop\\", 9) == 0) {
        const size_t a = 9, b = map.find('\\', a);
        if (b != std::string::npos)
            return std::string(g_langEn ? "Workshop" : "\xEC\x9B\x8C\xED\x81\xAC\xEC\x83\xB5") + "   " + map.substr(b + 1) + "   " + map.substr(a, b - a);
    }
    return map;
}

// ---- the window ----
static std::string ReportResButton(const char* name, int ypos, int wide, bool visible, const char* up, const char* down,
                                   const std::string& label, const char* cmd) {
    std::string b = std::string("\t\"") + name + "\"\n\t{\n\t\t\"ControlName\"\t\"BaseModHybridButton\"\n\t\t\"fieldName\"\t\"" + name + "\"\n";
    char buf[200];
    _snprintf_s(buf, sizeof(buf), _TRUNCATE, "\t\t\"xpos\"\t\"0\"\n\t\t\"ypos\"\t\"%d\"\n\t\t\"wide\"\t\"%d\"\n\t\t\"tall\"\t\"20\"\n\t\t\"visible\"\t\"%d\"\n",
        ypos, wide, visible ? 1 : 0);
    b += buf;
    b += "\t\t\"enabled\"\t\"1\"\n\t\t\"tabPosition\"\t\"0\"\n\t\t\"wrap\"\t\"1\"\n";
    b += std::string("\t\t\"navUp\"\t\"") + up + "\"\n\t\t\"navDown\"\t\"" + down + "\"\n";
    b += "\t\t\"labelText\"\t\"" + label + "\"\n\t\t\"style\"\t\"DefaultButton\"\n";
    b += std::string("\t\t\"command\"\t\"") + cmd + "\"\n\t}\n";
    return b;
}
static std::string ReportResLabel(const char* name, int tall, bool visible, const char* text) {
    char buf[700];
    _snprintf_s(buf, sizeof(buf), _TRUNCATE,
        "\t\"%s\"\n\t{\n\t\t\"ControlName\"\t\"Label\"\n\t\t\"fieldName\"\t\"%s\"\n"
        "\t\t\"xpos\"\t\"10\"\n\t\t\"ypos\"\t\"25\"\n\t\t\"wide\"\t\"478\"\n\t\t\"tall\"\t\"%d\"\n\t\t\"visible\"\t\"%d\"\n"
        "\t\t\"enabled\"\t\"1\"\n\t\t\"tabPosition\"\t\"0\"\n\t\t\"Font\"\t\"VideoSettingsDescription\"\n"
        "\t\t\"labelText\"\t\"%s\"\n\t\t\"textAlignment\"\t\"north-west\"\n\t\t\"wrap\"\t\"1\"\n"
        "\t\t\"fgcolor_override\"\t\"0 0 0 255\"\n\t\t\"bgcolor_override\"\t\"0 0 0 0\"\n\t\t\"noshortcutsyntax\"\t\"1\"\n\t}\n",
        name, name, tall, visible ? 1 : 0, text);
    return buf;
}
// Both pages are in the one dialog: page 1 (LblSoloReportInfo and a button per map) shows first; a map's button hides
// it and shows page 2 (LblSoloReportNote, TxtSoloReport, BtnSoloReportSave: ReportShowNotePage), so the dialog never
// closes in between.
static bool SoloReportRes() {
    std::string r = "\"Resource/UI/BaseModUI/KeyboardMouse.res\"\n{\n";
    r += "\t\"KeyboardMouse\"\n\t{\n\t\t\"ControlName\"\t\"Frame\"\n\t\t\"fieldName\"\t\"KeyboardMouse\"\n\t\t\"xpos\"\t\"0\"\n"
         "\t\t\"ypos\"\t\"0\"\n\t\t\"wide\"\t\"10\"\n\t\t\"tall\"\t\"5\"\n\t\t\"autoResize\"\t\"0\"\n\t\t\"visible\"\t\"1\"\n"
         "\t\t\"enabled\"\t\"1\"\n\t\t\"tabPosition\"\t\"0\"\n\t\t\"dialogstyle\"\t\"1\"\n\t}\n";
    r += ReportResLabel("LblSoloReportInfo", 20, true, "#Solo_ReportPickInfo");
    r += ReportResLabel("LblSoloReportNote", 35, false, "#Solo_ReportInfo");
    // a button per map; the first keeps the name the dialog's code looks for (BtnEditBindings)
    char buf[64];
    const int n = (int)g_reportMaps.size();
    std::vector<std::string> names;
    for (int i = 0; i < n; i++) {
        _snprintf_s(buf, sizeof(buf), _TRUNCATE, i == 0 ? "BtnEditBindings" : "BtnSoloReportMap%d", i);
        names.push_back(buf);
    }
    for (int i = 0; i < n; i++) {
        char cmd[32]; _snprintf_s(cmd, sizeof(cmd), _TRUNCATE, "SoloReportMap%d", i);
        std::string label = ReportMapLabel(g_reportMaps[i].map);
        for (char& c : label) if (c == '"' || c == '\\') c = c == '"' ? '\'' : '/';   // (a workshop map has backslashes, which KeyValues reads as escapes)
        r += ReportResButton(names[i].c_str(), 50 + 22 * i, 478, true, names[(i + n - 1) % n].c_str(), names[(i + 1) % n].c_str(),
                             label, cmd);
    }
    r += "\t\"TxtSoloReport\"\n\t{\n\t\t\"ControlName\"\t\"TextEntry\"\n\t\t\"fieldName\"\t\"TxtSoloReport\"\n"
         "\t\t\"xpos\"\t\"10\"\n\t\t\"ypos\"\t\"65\"\n\t\t\"wide\"\t\"478\"\n\t\t\"tall\"\t\"90\"\n\t\t\"visible\"\t\"0\"\n"
         "\t\t\"enabled\"\t\"1\"\n\t\t\"tabPosition\"\t\"1\"\n\t\t\"textHidden\"\t\"0\"\n\t\t\"editable\"\t\"1\"\n"
         "\t\t\"maxchars\"\t\"1000\"\n\t\t\"unicode\"\t\"1\"\n"
         "\t\t\"fgcolor_override\"\t\"255 255 255 255\"\n\t\t\"bgcolor_override\"\t\"40 40 40 255\"\n\t}\n";
    r += ReportResButton("BtnSoloReportSave", 165, 240, false, "BtnSoloReportSave", "BtnSoloReportSave", "#Solo_ReportSave", "SoloReportSend");
    r += kSoloOptionsResHidden;
    r += "}\n";
    return SoloWriteRes("solo_report.res", r);
}

// the C++ object behind a panel, if its class (RTTI name, e.g. ".?AVTextEntry@vgui@@") is the one asked for
static void* PanelObject(VPANEL p, const char* rtti) {
    void* obj = nullptr;
    __try {
        const char* module = IPanelCall<const char*>(66, p);
        obj = module ? IPanelCall<void*, VPANEL, const char*>(55, p, module) : nullptr;
        if (!obj) return nullptr;
        void** vt = *reinterpret_cast<void***>(obj);
        char* locator = reinterpret_cast<char*>(vt[-1]);          // RTTI Complete Object Locator
        char* type = *reinterpret_cast<char**>(locator + 12);       // its TypeDescriptor: the name at +8
        if (strcmp(type + 8, rtti) != 0) return nullptr;
    } __except (EXCEPTION_EXECUTE_HANDLER) { return nullptr; }
    return obj;
}
template <typename R, typename... A> static R VCallR(void* obj, int off, A... a) {
    typedef R(__thiscall * Fn)(void*, A...);
    return reinterpret_cast<Fn>((*reinterpret_cast<void***>(obj))[off / 4])(obj, a...);
}
template <typename... A> static void VCall(void* obj, int off, A... a) {
    typedef void(__thiscall * Fn)(void*, A...);
    reinterpret_cast<Fn>((*reinterpret_cast<void***>(obj))[off / 4])(obj, a...);
}
// BaseModUI's windows (the pause menu and its dialogs) sit under the GameUI panel (VEngineVGui GetPanel(PANEL_GAMEUIDLL = 1))
static VPANEL GameUiPanel() {
    typedef VPANEL(__thiscall * Fn)(void*, int);
    return reinterpret_cast<Fn>((*reinterpret_cast<void***>(g_enginevgui))[1])(g_enginevgui, 1);
}
// FindPanel that survives a bad panel on the way (skips it)
static VPANEL FindPanelSafe(VPANEL p, const char* name, int depth) {
    if (!p) return 0;
    const char* n = nullptr;
    int c = 0;
    __try { n = PanelName(p); c = PanelChildCount(p); } __except (EXCEPTION_EXECUTE_HANDLER) { return 0; }
    if (n && strcmp(n, name) == 0) return p;
    if (depth <= 0) return 0;
    for (int i = 0; i < c && i < 400; i++) {
        VPANEL ch = 0;
        __try { ch = PanelChild(p, i); } __except (EXCEPTION_EXECUTE_HANDLER) { continue; }
        VPANEL r = FindPanelSafe(ch, name, depth - 1);
        if (r) return r;
    }
    return 0;
}

static void* ReportMenuHide(bool hide);
static char* CallTarget(char* call) { return call + 5 + *reinterpret_cast<int*>(call + 1); }   // E8 rel32
// CBaseModPanel::GetSingleton().OpenWindow(type, caller, hidePrevious, null) (sig UiConfirmOpenSite: its two calls)
static void* ReportOpenWindow(int type, void* caller, bool hidePrevious) {
    char* site = Sig(SIG_UiConfirmOpenSite);
    if (!site) return nullptr;
    typedef void* (*SingletonFn)();
    typedef void* (__thiscall * OpenFn)(void*, const int*, void*, bool, void*);
    void* panel = reinterpret_cast<SingletonFn>(CallTarget(site + 7))();
    return panel ? reinterpret_cast<OpenFn>(CallTarget(site + 14))(panel, &type, caller, hidePrevious, nullptr) : nullptr;
}
static bool g_reportMenuSeen = false;   // F8: the pause menu came up (and was hidden at once)
static int g_reportMenuReshown = 0;     // F8: times the hidden pause menu was shown again (ReportDialogFrame; a few at most)
static void ReportDialogOpen() {
    g_reportPage = 1;
    g_reportMenuSeen = false;
    g_reportMenuReshown = 0;
    PatchKbmTitle();
    if (!g_kbmTitleCall || !IPanelOk() || !SoloReportRes()) { Log("report: no window (the dialog hook or vgui is missing)"); return; }
    ServerCommand("gameui_activate\n");
    g_reportDialogStep = 1;
    g_reportDialogAt = GetTickCount();
}
static unsigned g_faultCode = 0, g_faultAddr = 0;
static int ReportFaultFilter(EXCEPTION_POINTERS* e) {
    g_faultCode = e->ExceptionRecord->ExceptionCode;
    g_faultAddr = (unsigned)(size_t)e->ExceptionRecord->ExceptionAddress - (unsigned)(size_t)GetModuleHandleA("client.dll");
    return EXCEPTION_EXECUTE_HANDLER;
}
static void ReportDialogFrame() {
    if (!g_reportDialogStep) return;
    if (GetTickCount() - g_reportDialogAt > 5000) {
        Log(g_reportDialogStep == 1 ? "report: the pause menu did not come up - no window" : "report: the window's text box did not come up");
        __try { DumpPanels(GameUiPanel(), 0, 3); } __except (EXCEPTION_EXECUTE_HANDLER) {}
        g_reportDialogStep = 0;
        return;
    }
    __try {
        if (g_reportDialogStep == 1 || g_reportDialogStep > 10) {
            g_reportDialogStep = 1;
            VPANEL m = FindPanelSafe(GameUiPanel(), "InGameMainMenu", 8);
            if (!m) return;
            g_reportDialogStep = 11;
            // the pause menu only carries the dialog: hidden as soon as it shows, so only the blurred game is seen
            // until the dialog is up (the dialog hides it too, and its Done / Esc shows it again)
            if (IPanelCall<bool>(15, m)) { PanelSetVisible(m, false); g_reportMenuSeen = true; }
            else if (!g_reportMenuSeen && GetTickCount() - g_reportDialogAt > 400 && g_reportMenuReshown < 3) {
                // the menu was left hidden (it keeps its own visibility while the game UI is away): shown, so the
                // game takes it as up, and hidden again next frame like any other time
                PanelSetVisible(m, true);
                g_reportDialogAt = GetTickCount() - 200;   // (three times at most: then the 5 s limit ends it)
                ++g_reportMenuReshown;
                Log("report: the pause menu was left hidden - shown again");
            }
            if (!g_reportMenuSeen) { g_reportDialogStep = 1; return; }
            g_reportDialogStep = 12;
            void* menu = PanelObject(m, ".?AVInGameMainMenu@BaseModUI@@");
            g_reportDialogStep = 13;
            if (!menu) { Log("report: InGameMainMenu is not the class expected - no window"); g_reportDialogStep = 0; return; }
            g_soloOptsPending = GetTickCount();
            g_soloOptsKind = 2;
            if (Sig(SIG_UiConfirmOpenSite)) {
                // the keyboard/mouse dialog (WT_KEYBOARDMOUSE = 0x12) over the pause menu, as its OnCommand would
                // open it, but without waiting for the menu's buttons: a menu hidden at once never lays them out
                PanelSetVisible(m, false);
                void* dlg = ReportOpenWindow(0x12, menu, true);
                Log(dlg ? "report: opening the window" : "report: the dialog did not open");
                g_reportDialogStep = dlg ? 2 : 0;
                return;
            }
            // its OnCommand("KeyboardMouse") works on the menu's active control (+0x220, the button that was used): a
            // command from here has none, so the Guide button stands in for it
            void** active = reinterpret_cast<void**>(static_cast<char*>(menu) + 0x220);
            if (!*active) {
                VPANEL gb = FindPanelSafe(m, "BtnSoloGuide", 3);
                if (!gb) { g_reportDialogStep = 1; return; }   // (the menu's controls load a moment after it appears)
                void* btn = PanelObject(gb, ".?AVBaseModHybridButton@BaseModUI@@");
                if (!btn) { Log("report: the pause menu's Guide button is not the class expected - no window"); g_reportDialogStep = 0; return; }
                *active = btn;
            }
            Log("report: pause menu up - opening the window");
            VCall<const char*>(menu, 0x110, "KeyboardMouse");   // OnCommand: opens the dialog over the pause menu
            g_reportDialogStep = 2;
        } else {
            VPANEL b = FindPanelSafe(GameUiPanel(), "LblSoloReportInfo", 10);
            if (!b) { ReportMenuHide(true); return; }
            Log("report: window open (maps)");
            g_reportDialogStep = 0;
        }
    } __except (ReportFaultFilter(GetExceptionInformation())) {
        char m[160]; _snprintf_s(m, sizeof(m), _TRUNCATE, "report: fault opening the window (step %d, code %08X at client.dll+%X)",
            g_reportDialogStep, g_faultCode, g_faultAddr); Log(m);
        g_reportDialogStep = 0;
    }
}

// a map's button: page 1 hides, page 2 shows (the same dialog), and the text box gets set up and the focus
static void ReportShowNotePage(unsigned int from) {
    __try {
        VPANEL frame = from ? IPanelCall<VPANEL>(20, (VPANEL)from) : 0;   // the button's dialog
        if (!frame) { Log("report: no dialog for the note page"); return; }
        const int n = (int)g_reportMaps.size();
        for (int i = 0; i < n; i++) {
            char name[40]; _snprintf_s(name, sizeof(name), _TRUNCATE, i == 0 ? "BtnEditBindings" : "BtnSoloReportMap%d", i);
            VPANEL b = FindPanel(frame, name, 1);
            if (b) PanelSetVisible(b, false);
        }
        const char* hide[] = { "LblSoloReportInfo" };
        const char* show[] = { "LblSoloReportNote", "TxtSoloReport", "BtnSoloReportSave" };
        for (const char* h : hide) { VPANEL c = FindPanel(frame, h, 1); if (c) PanelSetVisible(c, false); }
        for (const char* sh : show) { VPANEL c = FindPanel(frame, sh, 1); if (c) PanelSetVisible(c, true); }
        g_reportPage = 2;
        {
            VPANEL t = FindPanel(frame, "TxtSoloReport", 1);
            if (!t) { Log("report: no text box on the note page"); return; }
            void* te = PanelObject(t, ".?AVTextEntry@vgui@@");
            if (te) {
                // its scheme font ("Default") is missing from the menus' scheme, so it would draw nothing: the
                // info label's font (Label::GetFont, +0x314) goes in (TextEntry::SetFont, +0x370)
                VPANEL lp = FindPanel(frame, "LblSoloReportNote", 1);
                void* lbl = lp ? PanelObject(lp, ".?AVLabel@vgui@@") : nullptr;
                const unsigned font = lbl ? VCallR<unsigned>(lbl, 0x314) : 0;
                if (font) VCall<unsigned>(te, 0x370, font);
                else Log("report: no font for the text box");
                VCall<bool>(te, 0x388, true);   // SetMultiline
                VCall<bool>(te, 0x3B0, true);   // SetWrap
                VCall<bool>(te, 0x390, true);   // SetVerticalScrollbar
                VCall<bool>(te, 0x394, true);   // SetCatchEnterKey: Enter is a new line
                IPanelCall<void, VPANEL, int>(48, t, 0);   // RequestFocus: type right away
                ReportImeHook();
                Log("report: note page");
            } else Log("report: the text box is not a TextEntry - note page without setup");
        }
    } __except (ReportFaultFilter(GetExceptionInformation())) {
        char m[160]; _snprintf_s(m, sizeof(m), _TRUNCATE, "report: fault showing the note page (code %08X at client.dll+%X)",
            g_faultCode, g_faultAddr); Log(m);
    }
}

// the text box's text (UTF-8) next to the window's button; returns the TextEntry (null: none found)
static void* ReportNoteText(unsigned int from, char* text, int size) {
    text[0] = 0;
    void* te = nullptr;
    __try {
        VPANEL frame = IPanelCall<VPANEL>(20, (VPANEL)from);   // the button's parent: the dialog
        VPANEL t = frame ? FindPanel(frame, "TxtSoloReport", 2) : 0;
        te = t ? PanelObject(t, ".?AVTextEntry@vgui@@") : nullptr;
        if (te) {
            // GetText(wchar_t*, int bytes) (+0x2E4), then UTF-8 here (the char* one goes through the engine's own
            // conversion)
            static wchar_t wide[2048];
            wide[0] = 0;
            VCall<wchar_t*, int>(te, 0x2E4, wide, (int)sizeof(wide));
            wide[2047] = 0;
            WideCharToMultiByte(CP_UTF8, 0, wide, -1, text, size, nullptr, nullptr);
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("report: fault reading the note"); text[0] = 0; }
    text[size - 1] = 0;
    return te;
}
static void ReportNoticeStart();
// a button of the window: SoloReportMap<n> (page 1: that map, on to the note), SoloReportSend (page 2: save)
static void ReportDialogCommand(const char* cmd, unsigned int from) {
    if (GetTickCount() - g_reportCmdAt < 500) return;
    g_reportCmdAt = GetTickCount();
    if (strncmp(cmd, "SoloReportMap", 13) == 0) {
        g_reportPick = atoi(cmd + 13);
        if (g_reportPick < 0) g_reportPick = 0;
        char m[160]; _snprintf_s(m, sizeof(m), _TRUNCATE, "report: map %d picked (%s)", g_reportPick,
            g_reportPick < (int)g_reportMaps.size() ? g_reportMaps[g_reportPick].map.c_str() : "?"); Log(m);
        ReportShowNotePage(from);
        return;
    }
    if (strcmp(cmd, "SoloReportSend") == 0 && IPanelOk()) {
        static char text[4096];
        void* te = ReportNoteText(from, text, (int)sizeof(text));
        std::string note(text);
        while (!note.empty() && (note.back() == ' ' || note.back() == '\n' || note.back() == '\r')) note.pop_back();
        if (!te) Log("report: no text box found - saved without a note");
        g_reportNote = note;
        ReportNoticeStart();   // ReportNoticeFrame: "saving...", the file, then "saved" / "not saved"
        return;
    } else Log("report: window closed - nothing saved");
    g_reportCloseStep = 1;   // ReportCloseFrame: the dialog, then the pause menu
    g_reportCloseAt = GetTickCount();
}

// after a button: the dialog's own "Back" (KeyboardMouse::OnCommand), then the pause menu's "ReturnToGame" a frame
// later (InGameMainMenu::OnCommand: hides the game UI and unpauses) - from GameFrame, not inside the button's message
static void ReportCloseFrame() {
    if (!g_reportCloseStep) return;
    if (GetTickCount() - g_reportCloseAt > 3000) { Log("report: the window did not close"); g_reportCloseStep = 0; return; }
    __try {
        if (g_reportCloseStep == 1) {
            VPANEL t = FindPanelSafe(GameUiPanel(), "LblSoloReportInfo", 10);
            VPANEL frame = t ? IPanelCall<VPANEL>(20, t) : 0;
            void* dlg = frame ? PanelObject(frame, ".?AVKeyboardMouse@BaseModUI@@") : nullptr;
            if (dlg) VCall<const char*>(dlg, 0x110, "Back");
            g_reportCloseStep = 2;
        } else {
            VPANEL m = FindPanelSafe(GameUiPanel(), "InGameMainMenu", 8);
            if (m && FindPanelSafe(GameUiPanel(), "LblSoloReportInfo", 10)) return;   // (the dialog still on its way out)
            void* menu = m ? PanelObject(m, ".?AVInGameMainMenu@BaseModUI@@") : nullptr;
            if (menu) VCall<const char*>(menu, 0x110, "ReturnToGame");
            Log(menu ? "report: window closed, back to the game" : "report: window closed (no pause menu)");
            g_reportCloseStep = 0;
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("report: fault closing the window"); g_reportCloseStep = 0; }
}

// Save shows the game's own wait screen ("Sending the report...") while the report goes to the server
// (solo_report_upload.h, on its own thread), then its message box over the pause menu: "Report sent" with the server's
// report number, "Report not sent" (saved on the Desktop instead) or "Report not saved"; OK goes back to the game.
// BaseModUI calls (sigs UiGameDataGet .. UiConfirmOpenSite): CUIGameData::Get()->OpenWaitScreen / CloseWaitScreen, and
// CBaseModPanel::GetSingleton().OpenWindow(WT_GENERICCONFIRMATION = 0xC, pause menu, true, null)->SetUsageData(data).
// GenericConfirmation::Data_t (0x30 bytes, its constructor zeroes them; SetUsageData copies it): +0 title, +4 message,
// +8 message as wide text (used instead of +4 when set: a label built from it as is), +0xC OK button on, +0x10 OK
// callback (void(*)(), called after the box closed), +0x14 OK button text (null: "OK").
// Without those (a sig missing) the report is still sent and the window just closes as before.
static int g_noticeStep = 0;          // 1 close the dialog, 2 wait screen, 3 build and send, 5 sending, 4 message box
static DWORD g_noticeAt = 0;
static int g_noticeResult = 2;        // 0 sent, 1 not sent (saved on the Desktop), 2 not saved anywhere, 3 not sent (saved in the game folder)
static int g_noticeId = 0;            // the server's report number
static std::string g_noticeText;      // the report while it is sent
static const DWORD SOLO_REPORT_SEND_WAIT = 40000;   // ms; WinHTTP gives up by itself within about 30 s

// localize.dll's Find (ILocalize slot 10, as LoadLocalization): a token's text, null when unknown
static const wchar_t* LocFind(const char* token) {
    HMODULE lm = GetModuleHandleA("localize.dll");
    CreateInterfaceFn ci = lm ? (CreateInterfaceFn)GetProcAddress(lm, "CreateInterface") : nullptr;
    void* loc = ci ? ci("Localize_001", nullptr) : nullptr;
    if (!loc) return nullptr;
    typedef wchar_t*(__thiscall * FindFn)(void*, const char*);
    __try { return reinterpret_cast<FindFn>((*reinterpret_cast<void***>(loc))[10])(loc, token); }
    __except (EXCEPTION_EXECUTE_HANDLER) { return nullptr; }
}
static void* UiGameData() {
    typedef void* (*Fn)();
    char* f = Sig(SIG_UiGameDataGet);
    return f ? reinterpret_cast<Fn>(f)() : nullptr;
}
static bool ReportNoticeReady() {
    return Sig(SIG_UiGameDataGet) && Sig(SIG_UiOpenWaitScreen) && Sig(SIG_UiCloseWaitScreen) && Sig(SIG_UiConfirmSetData) &&
           Sig(SIG_UiConfirmOpenSite);
}
// The pause menu stays hidden from Save to the game (BaseModUI shows it again whenever a window over it closes: the
// report dialog, the wait screen, the box), so only the blurred game shows between them. It is shown again once the
// game is back (g_noticeShowMenuAt), ready for the next Esc: until it really is visible again (the menu keeps its own
// visibility across the game UI going away and across maps, so one left hidden would make every Esc an empty screen).
static DWORD g_noticeShowMenuAt = 0;
static void* ReportMenuHide(bool hide) {
    VPANEL m = FindPanelSafe(GameUiPanel(), "InGameMainMenu", 8);
    if (m && IPanelCall<bool>(15, m) == hide) PanelSetVisible(m, !hide);
    return m ? PanelObject(m, ".?AVInGameMainMenu@BaseModUI@@") : nullptr;
}
static void ReportNoticeOkPressed() {   // the message box's OK (right after it closed): back to the game at once
    __try {
        void* menu = ReportMenuHide(true);
        if (menu) VCall<const char*>(menu, 0x110, "ReturnToGame");
        Log(menu ? "report: back to the game" : "report: no pause menu to leave");
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("report: fault going back to the game"); }
    g_noticeShowMenuAt = GetTickCount() + 600;
}
static void ReportNoticeStart() {
    g_noticeStep = 1;
    g_noticeAt = GetTickCount();
}
static void ReportNoticeBox(int result) {
    char* site = Sig(SIG_UiConfirmOpenSite);
    typedef void* (*SingletonFn)();
    typedef void* (__thiscall * OpenFn)(void*, const int*, void*, bool, void*);
    typedef void(__thiscall * SetFn)(void*, const void*);
    void* panel = reinterpret_cast<SingletonFn>(CallTarget(site + 7))();
    static const int kConfirm = 0xC;
    // the pause menu as its caller, hidden while the box is up (OpenWindow's hidePrevious; the box closing shows it
    // again, and OK's callback then leaves it for the game)
    VPANEL m = FindPanelSafe(GameUiPanel(), "InGameMainMenu", 8);
    void* menu = m ? PanelObject(m, ".?AVInGameMainMenu@BaseModUI@@") : nullptr;
    void* box = panel ? reinterpret_cast<OpenFn>(CallTarget(site + 14))(panel, &kConfirm, menu, menu != nullptr, nullptr) : nullptr;
    if (!box) { Log("report: no message box"); ReportNoticeOkPressed(); return; }
    static char data[0x30];
    memset(data, 0, sizeof(data));
    static const char* const kTitle[] = { "#Solo_ReportSentTitle", "#Solo_ReportSendFailTitle", "#Solo_ReportFailTitle", "#Solo_ReportSendFailTitle" };
    static const char* const kMsg[] = { "#Solo_ReportSentMsg", "#Solo_ReportSendFailMsg", "#Solo_ReportFailMsg", "#Solo_ReportSendFailMsgGame" };
    if (result < 0 || result > 3) result = 2;
    *reinterpret_cast<const char**>(data + 0x0) = kTitle[result];
    *reinterpret_cast<const char**>(data + 0x4) = kMsg[result];
    // sent: the message and the report number under it ("Report number #142"), as wide text (+8)
    static std::wstring sent;
    const wchar_t* msg = result == 0 && g_noticeId > 0 ? LocFind("Solo_ReportSentMsg") : nullptr;
    const wchar_t* num = msg ? LocFind("Solo_ReportSentNum") : nullptr;
    if (num) {
        wchar_t id[16];
        _snwprintf_s(id, 16, _TRUNCATE, L"#%d", g_noticeId);
        std::wstring n(num);
        const size_t at = n.find(L"%id%");
        if (at != std::wstring::npos) n.replace(at, 4, id); else n += std::wstring(L" ") + id;
        sent = std::wstring(msg) + L"\n" + n;
        *reinterpret_cast<const wchar_t**>(data + 0x8) = sent.c_str();
    }
    data[0xC] = 1;
    *reinterpret_cast<void(**)()>(data + 0x10) = &ReportNoticeOkPressed;
    reinterpret_cast<SetFn>(Sig(SIG_UiConfirmSetData))(box, data);
}
// Options > Play Solo > Reset Play Solo (BtnSoloReset): the game's message box asks first, with Reset and Cancel, over
// the page (its caller, hidden while the box is up and shown again when it closes). GenericConfirmation::Data_t as above,
// and (checked in client.dll: SetUsageData copies byte +0x18 to the box's Cancel flag, its OnCommand calls +0x1C with a
// null check) +0x18 Cancel button on, +0x1C Cancel callback, +0x20 Cancel button text. During a solo map Reset ends the
// game first (SoloResetFiles at its LevelShutdown).
static DWORD g_resetAskAt = 0;
static void SoloResetCancelled() { Log("reset: cancelled"); }
static void SoloResetConfirmed() {
    if (g_soloActive) {
        g_resetPending = true;
        // the pause menu's own Exit to main menu (a bare disconnect left the Options dialogs up over the main menu's
        // background, with the pause menu behind them)
        if (char* leave = Sig(SIG_UiLeaveGame)) {
            Log("reset: confirmed - leaving the solo game first (the pause menu's Exit to main menu)");
            __try { reinterpret_cast<void (*)()>(leave)(); return; }
            __except (EXCEPTION_EXECUTE_HANDLER) { Log("reset: fault leaving the game - disconnect instead"); }
        } else Log("reset: confirmed - no Exit to main menu (sig missing), disconnect instead");
        ServerCommand("disconnect\n");
    } else SoloResetFiles();
}
static void SoloResetAsk(unsigned int from) {
    if (GetTickCount() - g_resetAskAt < 1000) return;   // (one press can pass the hook more than once)
    g_resetAskAt = GetTickCount();
    char* site = Sig(SIG_UiConfirmOpenSite);
    if (!site || !Sig(SIG_UiConfirmSetData) || !IPanelOk()) { Log("reset: no message box (a sig missing) - nothing reset"); return; }
    void* page = nullptr;
    __try {
        VPANEL frame = from ? IPanelCall<VPANEL>(20, (VPANEL)from) : 0;   // GetParent: the page's dialog
        page = frame ? PanelObject(frame, ".?AVKeyboardMouse@BaseModUI@@") : nullptr;
    } __except (EXCEPTION_EXECUTE_HANDLER) { page = nullptr; }
    typedef void* (*SingletonFn)();
    typedef void* (__thiscall * OpenFn)(void*, const int*, void*, bool, void*);
    typedef void(__thiscall * SetFn)(void*, const void*);
    static const int kConfirm = 0xC;
    void* box = nullptr;
    __try {
        void* panel = reinterpret_cast<SingletonFn>(CallTarget(site + 7))();
        box = panel ? reinterpret_cast<OpenFn>(CallTarget(site + 14))(panel, &kConfirm, page, page != nullptr, nullptr) : nullptr;
    } __except (EXCEPTION_EXECUTE_HANDLER) { box = nullptr; }
    if (!box) { Log("reset: no message box - nothing reset"); return; }
    static char data[0x30];
    memset(data, 0, sizeof(data));
    *reinterpret_cast<const char**>(data + 0x0) = "#Solo_ResetTitle";
    *reinterpret_cast<const char**>(data + 0x4) = g_soloActive ? "#Solo_ResetMsgGame" : "#Solo_ResetMsg";
    data[0xC] = 1;
    *reinterpret_cast<void(**)()>(data + 0x10) = &SoloResetConfirmed;
    *reinterpret_cast<const char**>(data + 0x14) = "#Solo_ResetOk";
    data[0x18] = 1;
    *reinterpret_cast<void(**)()>(data + 0x1C) = &SoloResetCancelled;
    reinterpret_cast<SetFn>(Sig(SIG_UiConfirmSetData))(box, data);
    Log(g_soloActive ? "reset: asking (during a solo map)" : "reset: asking");
}

// steps 3 and 5: build the report and send it, then wait for the server (true: still waiting). Sets g_noticeResult.
// (Its own function: ReportNoticeFrame's __try cannot hold the strings.)
static bool ReportNoticeSend(DWORD now) {
    if (g_noticeStep == 3) {
        // the log cut into maps (ReportWrite) and a moment on the screen first
        if (g_reportBusy || now - g_noticeAt < 800) return true;
        g_noticeText = ReportBuild(g_reportNote);
        g_noticeId = 0;
        if (g_noticeText.empty()) g_noticeResult = 2;
        else if (ReportUploadStart(ReportForSending(g_noticeText), g_langEn ? "en" : "ko")) {
            Log("report: sending");
            g_noticeStep = 5;
            g_noticeAt = now;
            return true;
        } else {
            Log("report: could not start sending");
            g_noticeResult = ReportSaveDesktop(g_noticeText);
        }
    } else {
        int status = 0, id = 0;
        const bool done = ReportUploadPoll(&status, &id) != 0;
        const bool late = !done && now - g_noticeAt > SOLO_REPORT_SEND_WAIT;
        if (!done && !late) return true;
        char m[160];
        if (late) _snprintf_s(m, sizeof(m), _TRUNCATE, "report: no answer from the server in %d s", (int)(SOLO_REPORT_SEND_WAIT / 1000));
        else _snprintf_s(m, sizeof(m), _TRUNCATE, "report: server answered %d (report #%d, error %u, %d ms)", status, id,
            (unsigned)g_uploadErr, (int)(now - g_noticeAt));
        Log(m);
        if (done && status == 200) { g_noticeResult = 0; g_noticeId = id; }
        else g_noticeResult = ReportSaveDesktop(g_noticeText);
    }
    g_noticeText.clear();
    return false;
}
static void ReportNoticeFrame() {
    const DWORD now = GetTickCount();
    if (g_noticeShowMenuAt && (int)(now - g_noticeShowMenuAt) >= 0 && !g_noticeStep && !g_reportDialogStep) {
        __try {
            VPANEL m = FindPanelSafe(GameUiPanel(), "InGameMainMenu", 8);
            if (!m) { g_noticeShowMenuAt = 0; Log("report: no pause menu to show again"); }
            else if (IPanelCall<bool>(15, m)) { g_noticeShowMenuAt = 0; Log("report: pause menu visible again"); }
            else PanelSetVisible(m, true);   // checked again next frame
        } __except (EXCEPTION_EXECUTE_HANDLER) { g_noticeShowMenuAt = 0; }
    }
    if (!g_noticeStep) return;
    typedef void(__thiscall * OpenWaitFn)(void*, const char*, float, void*);
    typedef void(__thiscall * CloseWaitFn)(void*, void*, const char*);
    __try {
        if (g_noticeStep == 1) {   // the report dialog goes (back to the pause menu)
            VPANEL t = FindPanelSafe(GameUiPanel(), "LblSoloReportInfo", 10);
            VPANEL frame = t ? IPanelCall<VPANEL>(20, t) : 0;
            void* dlg = frame ? PanelObject(frame, ".?AVKeyboardMouse@BaseModUI@@") : nullptr;
            if (dlg) VCall<const char*>(dlg, 0x110, "Back");
            ReportMenuHide(true);
            g_noticeStep = 2;
            g_noticeAt = now;
        } else if (g_noticeStep == 2) {
            ReportMenuHide(true);
            if (FindPanelSafe(GameUiPanel(), "LblSoloReportInfo", 10) && now - g_noticeAt < 2000) return;
            void* ui = ReportNoticeReady() ? UiGameData() : nullptr;
            if (ui) reinterpret_cast<OpenWaitFn>(Sig(SIG_UiOpenWaitScreen))(ui, "#Solo_ReportSending", 0.0f, nullptr);
            else Log("report: no wait screen (a BaseModUI sig is missing)");
            g_noticeStep = 3;
            g_noticeAt = now;
        } else if (g_noticeStep == 3 || g_noticeStep == 5) {
            ReportMenuHide(true);
            if (ReportNoticeSend(now)) return;
            void* ui = ReportNoticeReady() ? UiGameData() : nullptr;
            if (!ui) { g_noticeStep = 0; ReportNoticeOkPressed(); return; }
            reinterpret_cast<CloseWaitFn>(Sig(SIG_UiCloseWaitScreen))(ui, nullptr, nullptr);
            g_noticeStep = 4;
            g_noticeAt = now;
        } else {
            // CloseWaitScreen only marks the wait screen: its think then calls NavigateBack (vfunc +0x3F8), which does
            // nothing on a wait screen with no window to go back to (+0x284 off, as ours is). Left like that, BaseModUI
            // still counts it as the open wait screen, and the next window brings it back, stuck. So it is closed here
            // with Frame::Close (+0x350: OnClose, which tells BaseModUI the window is gone).
            ReportMenuHide(true);
            VPANEL w = FindPanelSafe(GameUiPanel(), "GenericWaitScreen", 8);
            if (w && IPanelCall<bool>(15, w)) {
                if (now - g_noticeAt < 150) return;   // (its own close first, should it have a window to go back to)
                void* ws = PanelObject(w, ".?AVGenericWaitScreen@BaseModUI@@");
                if (ws) VCall(ws, 0x350);
                Log(ws ? "report: wait screen closed" : "report: the wait screen is not the class expected - left up");
            }
            g_noticeStep = 0;
            ReportNoticeBox(g_noticeResult);
        }
    } __except (ReportFaultFilter(GetExceptionInformation())) {
        char m[160]; _snprintf_s(m, sizeof(m), _TRUNCATE, "report: fault in the save notice (step %d, code %08X at client.dll+%X)",
            g_noticeStep, g_faultCode, g_faultAddr); Log(m);
        g_noticeStep = 0;
    }
}

// ---- PeTI Workshop map rating dialog (RateMapDialog) for co-op chambers played solo ----
// When a PeTI Workshop map ends, voting_dialog.nut's callvote() runs RequestMapRating(), which broadcasts
// "OnRequestMapRating" on the client. In vanilla Portal 2, co-op queue mode (CBaseModPanel +0x2CC == 1) is handled
// by CCommunityCoopManager over an online IMatchSession, while CUIGameData::OnEvent opens RateMapDialog locally only
// when mode is 0 (SP queue) or 2 (SP quick play) and cm_current_community_map is non-empty. In Play Solo there is no
// match session, so keeping mode == 1 (so "Return to Queue" returns to the co-op queue and GetNextCommunityMap reads
// the co-op queue) while patching only these four client.dll sites during SoloActivate makes RateMapDialog open,
// vote, return to the co-op queue, and launch the next co-op chamber in Play Solo cleanly:
//   1. RateMapModeCheck  (2B): NOP the mode!=0 && mode!=2 jne so OnRequestMapRating opens RateMapDialog in mode 1
//   2. RateMapFooterNext (2B): jmp past the online co-op has-next byte straight to GetNextCommunityMap()
//   3. RateMapNextJump   (7B): NOP the mode switch jmp in LaunchNextOrWait so mode 1 uses the local download+launch path
//   4. RateMapOpenNext   (4B): redirect OpenWindow(WT_FADEOUTSTARTGAME) in LaunchMap to RateMapOpenNextHook (ss_map solo)
// Sites 2-4 are patched together (all or nothing, plus KeyValuesGetString), so "Next Puzzle" can never launch singleplayer.
// If RateMapDialog still does not appear (e.g. a Workshop map started from console without a Workshop ID, or a missing
// signature), solo_rate_requested starts a 2.5 s fallback timer (RateFallbackFrame) that leaves cleanly to the main menu.
typedef void*(__thiscall* RateMapOpenWinFn)(void* panel, const int* wt, void* caller, bool hidePrev, void* kv);
static RateMapOpenWinFn g_origRateMapOpenWin = nullptr;
static char* g_rateModeAt = nullptr;
static unsigned char g_rateModeOrig[2] = { 0 };
static char* g_rateFooterAt = nullptr;
static unsigned char g_rateFooterOrig[2] = { 0 };
static char* g_rateNextAt = nullptr;
static unsigned char g_rateNextOrig[7] = { 0 };
static char* g_rateOpenAt = nullptr;
static unsigned char g_rateOpenOrig[4] = { 0 };
static DWORD g_rateFallbackAt = 0;

static void RateMapReadNext(void* kv, void* caller, char* out, size_t size, unsigned int* lo, unsigned int* hi) {
    out[0] = 0; *lo = 0; *hi = 0;
    char* getString = Sig(SIG_KeyValuesGetString);
    if (kv && getString) {
        typedef const char*(__thiscall* KvGetStringFn)(void*, const char*, const char*);
        __try {
            const char* s = reinterpret_cast<KvGetStringFn>(getString)(kv, "map", "");
            if (s) strncpy_s(out, size, s, _TRUNCATE);
        } __except (EXCEPTION_EXECUTE_HANDLER) { out[0] = 0; }
    }
    if (caller) {
        __try {
            *lo = *reinterpret_cast<const unsigned int*>(reinterpret_cast<const char*>(caller) + 0x8A8);
            *hi = *reinterpret_cast<const unsigned int*>(reinterpret_cast<const char*>(caller) + 0x8AC);
        } __except (EXCEPTION_EXECUTE_HANDLER) { *lo = 0; *hi = 0; }
    }
}

// (RateMapOpenNextHook: leave this game for the next chamber at once, the queue mode kept)
static void RateNextLeaveGame() {
    void* basePanel = nullptr;
    int mode = -1;
    __try { basePanel = g_baseModPanelGet ? g_baseModPanelGet() : nullptr; if (basePanel) mode = *reinterpret_cast<int*>(static_cast<char*>(basePanel) + 0x2CC); }
    __except (EXCEPTION_EXECUTE_HANDLER) { basePanel = nullptr; }
    if (!ClientCmdNow("gameui_hide") || !ClientCmdNow("disconnect"))
        Log("workshop: no ExecuteClientCmd - next chamber without leaving this game first");
    if (basePanel && mode >= 0) {
        __try {
            int* at = reinterpret_cast<int*>(static_cast<char*>(basePanel) + 0x2CC);
            if (*at != mode) {
                char t[120];
                _snprintf_s(t, sizeof(t), _TRUNCATE, "workshop: queue mode %d after leaving - back to %d", *at, mode);
                Log(t);
                *at = mode;
            }
        } __except (EXCEPTION_EXECUTE_HANDLER) {}
    }
}

static void* __fastcall RateMapOpenNextHook(void* panel, void*, const int* wt, void* caller, bool hidePrev, void* kv) {
    if (!g_soloActive) {
        return g_origRateMapOpenWin ? g_origRateMapOpenWin(panel, wt, caller, hidePrev, kv) : nullptr;
    }
    char name[MAX_PATH];
    unsigned int lo = 0, hi = 0;
    RateMapReadNext(kv, caller, name, sizeof(name), &lo, &hi);
    std::string map = name;
    for (char& c : map) if (c == '/') c = '\\';
    if (map.empty() || map.find_first_of("\";\n\r") != std::string::npos) {
        Log("workshop: rate dialog next map - invalid map name");
        return nullptr;
    }
    char m[400];
    _snprintf_s(m, sizeof(m), _TRUNCATE, "workshop: rate dialog next co-op chamber %llu solo -> %s",
        (static_cast<unsigned long long>(hi) << 32) | lo, map.c_str());
    Log(m);
    // leave this game at once, as the game itself does before it starts a map with no match session ("gameui_hide",
    // then ExecuteClientCmd "disconnect", which runs now), then start the map through the client's command buffer, as
    // the game's FadeOutStartGame sends its "map"/"ss_map" (ClientCmd_Unrestricted). Tried and dropped on the way:
    // - ss_map from the server's buffer while still in this game: the new server started while both splitscreen
    //   clients were still in this one; they never connected to it ("Disconnect: Server shutting down").
    // - the pause menu's Exit to main menu (SIG_UiLeaveGame): it closes a match session instead of disconnecting when
    //   there is one (the co-op queue's); that disconnect came after the new map had loaded and dropped both clients.
    // The queue mode (CBaseModPanel +0x2CC, 1: co-op queue) and the map's file number are put back after leaving, so
    // this map's end opens this dialog again and its Next reads the co-op queue.
    RateNextLeaveGame();
    CoopSetCommunityMapId(lo, hi);
    g_soloStartTick = GetTickCount();
    PlaySoloMark(g_soloStartTick ? g_soloStartTick : 1);
    g_wsLaunchMap = map;
    g_wsLaunchId = (static_cast<unsigned long long>(hi) << 32) | lo;
    g_cmCoopSet = true;
    const std::string line = "exec solo; cm_is_current_community_map_coop 1; ss_map " + map + "\n";
    if (!ClientCmdUnrestricted(line.c_str())) {
        Log("workshop: no client command buffer - next chamber from the server's");
        ServerCommand("exec solo\n");
        ServerCommand("cm_is_current_community_map_coop 1\n");
        ServerCommand(("ss_map " + map + "\n").c_str());
    }
    return nullptr;
}

static void PatchRateMap() {
    if (!g_rateModeAt) {
        char* at = Sig(SIG_RateMapModeCheck);
        if (at) {
            static const unsigned char kNop2[2] = { 0x90, 0x90 };
            __try {
                if ((unsigned char)at[0] == 0x75) {
                    memcpy(g_rateModeOrig, at, 2);
                    if (HudWrite(at, kNop2, 2)) {
                        g_rateModeAt = at;
                        Log("workshop: RateMapDialog enabled for co-op queue solo");
                    }
                }
            } __except (EXCEPTION_EXECUTE_HANDLER) {}
        }
    }
    if (!g_rateOpenAt) {
        char* footer = Sig(SIG_RateMapFooterNext);
        char* nextJmp = Sig(SIG_RateMapNextJump);
        char* openCall = Sig(SIG_RateMapOpenNext);
        char* getString = Sig(SIG_KeyValuesGetString);
        if (footer && nextJmp && openCall && getString) {
            static const unsigned char kFooterJmp[2] = { 0xEB, 0x0F };
            static const unsigned char kNop7[7] = { 0x90, 0x90, 0x90, 0x90, 0x90, 0x90, 0x90 };
            __try {
                if ((unsigned char)footer[0] == 0x74 && (unsigned char)footer[1] == 0x05 &&
                    (unsigned char)nextJmp[0] == 0xFF && (unsigned char)nextJmp[1] == 0x24 && (unsigned char)nextJmp[2] == 0x85 &&
                    (unsigned char)openCall[0] == 0xE8) {
                    memcpy(g_rateFooterOrig, footer, 2);
                    memcpy(g_rateNextOrig, nextJmp, 7);
                    memcpy(g_rateOpenOrig, openCall + 1, 4);
                    g_origRateMapOpenWin = reinterpret_cast<RateMapOpenWinFn>(RelTarget(openCall + 1));
                    const int rel = static_cast<int>(reinterpret_cast<char*>(&RateMapOpenNextHook) - (openCall + 5));
                    if (HudWrite(openCall + 1, reinterpret_cast<const unsigned char*>(&rel), 4)) {
                        g_rateOpenAt = openCall;
                        if (HudWrite(footer, kFooterJmp, 2) && HudWrite(nextJmp, kNop7, 7)) {
                            g_rateFooterAt = footer;
                            g_rateNextAt = nextJmp;
                            Log("workshop: RateMapDialog Next Puzzle hooked for Play Solo");
                        } else {
                            // keep atomic: roll back openCall if footer or nextJmp write failed
                            HudWrite(openCall + 1, g_rateOpenOrig, 4);
                            if (g_rateFooterAt) { HudWrite(g_rateFooterAt, g_rateFooterOrig, 2); g_rateFooterAt = nullptr; }
                            g_rateOpenAt = nullptr;
                        }
                    }
                }
            } __except (EXCEPTION_EXECUTE_HANDLER) {}
        }
    }
}

static void UnpatchRateMap() {
    g_rateFallbackAt = 0;
    if (g_rateModeAt) { HudWrite(g_rateModeAt, g_rateModeOrig, 2); g_rateModeAt = nullptr; }
    if (g_rateFooterAt) { HudWrite(g_rateFooterAt, g_rateFooterOrig, 2); g_rateFooterAt = nullptr; }
    if (g_rateNextAt) { HudWrite(g_rateNextAt, g_rateNextOrig, 7); g_rateNextAt = nullptr; }
    if (g_rateOpenAt) { HudWrite(g_rateOpenAt + 1, g_rateOpenOrig, 4); g_rateOpenAt = nullptr; }
}

static void RateFallbackFrame() {
    if (!g_rateFallbackAt) return;
    if (!g_soloActive) { g_rateFallbackAt = 0; return; }
    bool open = false;
    __try {
        if (IPanelOk()) {
            VPANEL r = FindPanelSafe(GameUiPanel(), "RateMapDialog", 8);
            open = r && IPanelCall<bool>(15, r);   // IsVisible
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {}
    if (open) {
        g_rateFallbackAt = 0;
        Log("workshop: RateMapDialog opened");
        return;
    }
    if (static_cast<int>(GetTickCount() - g_rateFallbackAt) < 0) return;
    g_rateFallbackAt = 0;
    if (char* leave = Sig(SIG_UiLeaveGame)) {
        Log("workshop: RateMapDialog did not open (no Workshop ID or sig missing) - leaving to main menu");
        __try { reinterpret_cast<void (*)()>(leave)(); return; }
        __except (EXCEPTION_EXECUTE_HANDLER) { Log("workshop: fault leaving game - disconnect instead"); }
    } else {
        Log("workshop: RateMapDialog did not open - disconnect instead");
    }
    ServerCommand("disconnect\n");
}

// tests (solo_report_ui): type into the window's text box (TextEntry::SetText(const wchar_t*), +0x2E0, as typed keys
// arrive) or press a button
static void ReportUiText(const char* text) {
    __try {
        VPANEL t = IPanelOk() ? FindPanelSafe(GameUiPanel(), "TxtSoloReport", 10) : 0;
        void* te = t ? PanelObject(t, ".?AVTextEntry@vgui@@") : nullptr;
        static wchar_t wide[1024];
        wide[0] = 0;
        MultiByteToWideChar(CP_UTF8, 0, text, -1, wide, 1024);
        if (te) VCall<const wchar_t*>(te, 0x2E0, wide);
        char m[160]; int n = _snprintf_s(m, sizeof(m), _TRUNCATE, "report test: %s, bytes", te ? "text set" : "no text box");
        for (int i = 0; text[i] && i < 12 && n > 0 && n < 150; i++) n += _snprintf_s(m + n, sizeof(m) - n, _TRUNCATE, " %02X", (unsigned char)text[i]);
        Log(m);
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("report test: fault"); }
}
static VPANEL ReportUiBox() {
    __try { return IPanelOk() ? FindPanelSafe(GameUiPanel(), "LblSoloReportInfo", 10) : 0; } __except (EXCEPTION_EXECUTE_HANDLER) { return 0; }
}
// Korean (and other IME) typing in the report box. The game drops every syllable the IME commits together with the
// start of the next one ("안녕하세요." keeps only "요."): vgui2's OnIMEComposition reads the result string with
// ImmGetCompositionStringW when the queued message is handled later in the frame, and by then the IME has already
// cleared it; only the last syllable, committed alone by a non-Korean key, survives. So while the report box exists
// we read the result string in the game window's own message handler, at once, and type it into the box ourselves
// (TextEntry::OnKeyTyped, +0x17C, the path a typed key takes). The result flags are taken off the message the game
// gets, and the WM_IME_CHAR / WM_CHAR copies of those characters are eaten, so nothing comes in twice. The
// composition (the syllable being built) still goes the game's way and draws in the box as before.
static HWND g_imeWnd = nullptr;
static WNDPROC g_imeOrigProc = nullptr;
static bool g_imeUnicode = false;
static wchar_t g_imeEaten[64];        // characters we typed in: their WM_CHAR copies are dropped
static int g_imeEatenN = 0;
static DWORD g_imeEatenAt = 0;
static void* ReportImeBox() {
    __try {
        VPANEL t = IPanelOk() ? FindPanelSafe(GameUiPanel(), "TxtSoloReport", 10) : 0;
        if (!t || !IPanelCall<bool>(15, t)) return nullptr;   // IsVisible
        return PanelObject(t, ".?AVTextEntry@vgui@@");
    } __except (EXCEPTION_EXECUTE_HANDLER) { return nullptr; }
}
static int ReportImeType(void* te, const wchar_t* s, int n) {
    int typed = 0;
    __try {
        for (int i = 0; i < n; i++) {
            if (!s[i]) break;
            VCall<wchar_t>(te, 0x17C, s[i]);   // OnKeyTyped
            if (g_imeEatenN < 64) g_imeEaten[g_imeEatenN++] = s[i];
            typed++;
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("report: ime type fault"); }
    g_imeEatenAt = GetTickCount();
    return typed;
}
static LRESULT CALLBACK ReportImeProc(HWND h, UINT msg, WPARAM wp, LPARAM lp) {
    const LPARAM kResult = 0x1E00;   // GCS_RESULTREADSTR | GCS_RESULTREADCLAUSE | GCS_RESULTSTR | GCS_RESULTCLAUSE
    if (msg == WM_IME_COMPOSITION && (lp & GCS_RESULTSTR)) {
        void* te = ReportImeBox();
        if (te) {
            HIMC imc = ImmGetContext(h);
            if (imc) {
                wchar_t res[64];
                LONG bytes = ImmGetCompositionStringW(imc, GCS_RESULTSTR, res, sizeof(res) - sizeof(wchar_t));
                ImmReleaseContext(h, imc);
                if (bytes > 0) {
                    if (GetTickCount() - g_imeEatenAt > 1000) g_imeEatenN = 0;
                    ReportImeType(te, res, bytes / 2);
                    lp &= ~kResult;
                }
            }
        }
    } else if ((msg == WM_IME_CHAR || msg == WM_CHAR) && wp > 0x7F && g_imeEatenN > 0) {
        if (GetTickCount() - g_imeEatenAt > 1000) g_imeEatenN = 0;
        for (int i = 0; i < g_imeEatenN; i++) {
            if (g_imeEaten[i] != (wchar_t)wp) continue;
            if (msg == WM_CHAR) {   // each character comes once as WM_CHAR: forget it then
                memmove(g_imeEaten + i, g_imeEaten + i + 1, (g_imeEatenN - i - 1) * sizeof(wchar_t));
                g_imeEatenN--;
            }
            return 0;
        }
    }
    return g_imeUnicode ? CallWindowProcW(g_imeOrigProc, h, msg, wp, lp) : CallWindowProcA(g_imeOrigProc, h, msg, wp, lp);
}
static BOOL CALLBACK ReportImeFindWnd(HWND h, LPARAM out) {
    DWORD pid = 0;
    GetWindowThreadProcessId(h, &pid);
    char cls[32];
    if (pid == GetCurrentProcessId() && GetClassNameA(h, cls, sizeof(cls)) && strcmp(cls, "Valve001") == 0) {
        *reinterpret_cast<HWND*>(out) = h;
        return FALSE;
    }
    return TRUE;
}
// hooked the first time the report window opens (the game window exists by then)
static void ReportImeHook() {
    if (g_imeOrigProc) return;
    HWND h = nullptr;
    EnumWindows(ReportImeFindWnd, reinterpret_cast<LPARAM>(&h));
    if (!h) { Log("report: no game window for IME"); return; }
    g_imeWnd = h;
    g_imeUnicode = IsWindowUnicode(h) != FALSE;
    g_imeOrigProc = reinterpret_cast<WNDPROC>(g_imeUnicode
        ? SetWindowLongPtrW(h, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(ReportImeProc))
        : SetWindowLongPtrA(h, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(ReportImeProc)));
    Log(g_imeOrigProc ? "report: IME hook on" : "report: IME hook failed");
}
static void ReportImeUnhook() {
    if (!g_imeOrigProc || !g_imeWnd) return;
    const LONG_PTR cur = g_imeUnicode ? GetWindowLongPtrW(g_imeWnd, GWLP_WNDPROC) : GetWindowLongPtrA(g_imeWnd, GWLP_WNDPROC);
    if (cur == reinterpret_cast<LONG_PTR>(ReportImeProc)) {   // only when nobody hooked over us
        if (g_imeUnicode) SetWindowLongPtrW(g_imeWnd, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(g_imeOrigProc));
        else SetWindowLongPtrA(g_imeWnd, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(g_imeOrigProc));
        g_imeOrigProc = nullptr;
    }
}

static void ReportUiTest(const CCommand& args) {
    // "ime <utf-8 hex>": type committed IME text the way the window hook does
    if (_stricmp(args.argv[1], "ime") == 0 && args.argc >= 3) {
        const std::string h = args.argv[2];
        std::string s;
        for (size_t i = 0; i + 1 < h.size(); i += 2) s += (char)strtol(h.substr(i, 2).c_str(), nullptr, 16);
        wchar_t w[64] = { 0 };
        const int n = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, w, 63);
        void* te = ReportImeBox();
        Log(te ? "report test: ime typed" : "report test: ime no box");
        if (te && n > 1) ReportImeType(te, w, n - 1);
        return;
    }
    if (_stricmp(args.argv[1], "text") == 0) {
        std::string s;
        for (int i = 2; i < args.argc; i++) { if (i > 2) s += ' '; s += args.argv[i]; }
        // "hex <utf-8 bytes>": the console splits non-ASCII text into single bytes, so Korean comes this way
        if (args.argc >= 4 && _stricmp(args.argv[2], "hex") == 0) {
            const std::string h = args.argv[3];
            s.clear();
            for (size_t i = 0; i + 1 < h.size(); i += 2) s += (char)strtol(h.substr(i, 2).c_str(), nullptr, 16);
        }
        ReportUiText(s.c_str());
        return;
    }
    if (_stricmp(args.argv[1], "testdir") == 0) { g_reportNoDesktop = true; Log("report test: files go to the game folder"); return; }
    // "url <url>": send to another server (a local "wrangler dev"); the console splits the url at each ':', so the
    // pieces are joined back without spaces
    if (_stricmp(args.argv[1], "url") == 0 && args.argc >= 3) {
        std::string u;
        for (int i = 2; i < args.argc; i++) u += args.argv[i];
        g_reportUploadUrl = std::wstring(u.begin(), u.end());
        Log(("report test: sending to " + u).c_str());
        return;
    }
    VPANEL box = ReportUiBox();
    if (!box) { Log("report test: no window"); return; }
    g_reportCmdAt = 0;
    if (_stricmp(args.argv[1], "map") == 0 && args.argc >= 3) {
        const std::string c = std::string("SoloReportMap") + args.argv[2];
        ReportDialogCommand(c.c_str(), box);
        return;
    }
    ReportDialogCommand(_stricmp(args.argv[1], "send") == 0 ? "SoloReportSend" : "SoloReportClose", box);
}

// tests: solo_after <ms> <command...> - a console command after real milliseconds (the engine's "wait" is off, and
// the pause menu may stop the script clock)
struct AfterCmd { DWORD at; std::string cmd; };
static std::vector<AfterCmd> g_afterCmds;
// solo_client_in (solo/bot.nut SoloHookCatapults): the script holds its many ping menu commands (dozens of goo boxes and
// clip floors on a Puzzle Maker map, sent through player 1's client) until the client is fully in the game and the
// server's catch-up ticks after the load are over. Sent earlier, they all went through the client in one frame and
// overflowed its 4000-byte reliable stream ("loopback:send reliable stream overflow"): the client could send nothing
// more for the whole map. The command itself arrives during the client's sign-on, so this waits for sign-on state 6,
// then one more second of real time, then calls SoloClientIn (or after 30 s with no sign-on state to read).
static bool g_clientInPending = false;
static DWORD g_clientInFullAt = 0, g_clientInAskedAt = 0;
static void ClientInFrame() {
    if (!g_clientInPending) return;
    if (!g_soloActive) { g_clientInPending = false; return; }
    const DWORD now = GetTickCount();
    const int st = EngineClientSignon();
    if (st < 0 && now - g_clientInAskedAt < 30000) return;
    if (st >= 0 && st < 6) { g_clientInFullAt = 0; return; }
    if (st == 6 && !g_clientInFullAt) { g_clientInFullAt = now ? now : 1; return; }
    if (st == 6 && now - g_clientInFullAt < 1000) return;
    g_clientInPending = false;
    char m[96];
    _snprintf_s(m, sizeof(m), _TRUNCATE, "client in: sign-on %d after %u ms - ping menu data may go", st, now - g_clientInAskedAt);
    Log(m);
    ServerCommand("script if (\"SoloClientIn\" in getroottable()) SoloClientIn()\n");
}

static void AfterFrame() {
    const DWORD now = GetTickCount();
    for (size_t i = 0; i < g_afterCmds.size();) {
        if ((int)(now - g_afterCmds[i].at) >= 0) {
            std::string c = g_afterCmds[i].cmd + "\n";
            g_afterCmds.erase(g_afterCmds.begin() + i);
            ServerCommand(c.c_str());
        } else i++;
    }
}
static void AfterAdd(const CCommand& args) {
    if (args.argc < 3) return;
    AfterCmd a;
    a.at = GetTickCount() + (DWORD)atoi(args.argv[1]);
    for (int i = 2; i < args.argc; i++) { if (i > 2) a.cmd += ' '; a.cmd += args.argv[i]; }
    g_afterCmds.push_back(a);
}

static void DumpPanels(VPANEL p, int depth, int maxDepth) {
    const char* n = PanelName(p);
    char line[200];
    _snprintf_s(line, sizeof(line), _TRUNCATE, "vgui %*s%s (%d)", depth * 2, "", n ? n : "?", PanelChildCount(p));
    Log(line);
    if (depth >= maxDepth) return;
    int c = PanelChildCount(p);
    for (int i = 0; i < c && i < 200; i++) DumpPanels(PanelChild(p, i), depth + 1, maxDepth);
}
static VPANEL g_stackPanel = 0;
// "<name>=<0|1>" (a name ending in '*' matches every child starting with it) on the element's children
static void SetByName(VPANEL panel, const char* spec) {
    const char* eq = strchr(spec, '=');
    if (!eq) return;
    size_t len = (size_t)(eq - spec);
    bool prefix = len > 0 && spec[len - 1] == '*';
    if (prefix) len--;
    bool vis = eq[1] == '1';
    int c = PanelChildCount(panel);
    for (int i = 0; i < c; i++) {
        VPANEL ch = PanelChild(panel, i);
        const char* n = PanelName(ch);
        if (!n) continue;
        if (prefix ? strncmp(n, spec, len) == 0 : (strlen(n) == len && strncmp(n, spec, len) == 0)) PanelSetVisible(ch, vis);
    }
}
static VPANEL StatsPanel() {
    if (!IPanelOk()) return 0;
    VPANEL root = ClientRoot();
    return root ? FindPanel(root, "ChallengeStats", 6) : 0;   // (looked up each time: the HUD is rebuilt per map)
}
static void CounterVisible(bool on) {
    __try {
        VPANEL p = StatsPanel();
        if (!p) return;
        // single-player's stock box and time row (the .res default) never show in co-op; neither does the swap
        // count box any more: the no-swap badge (BadgeSet) took its corner
        (void)on;
        const char* spec[6] = { "StockBg=0", "TimeLabel=0", "TimeCountLabel=0", "CounterBg=0", "PortalsLabel=0",
                                "PortalCountLabel=0" };
        for (const char* sp : spec) SetByName(p, sp);
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("stack hud: counter fault"); }
}
// ---- the no-swap badge (upper left; the swap count box it replaced was lower right) ----
// Frames Nsb00 .. NsbNN on the challenge-stats element (tools/badgefizzle.py, tools/stackhud.py): Nsb00 the badge,
// the last its dashed outline, the ones between its fizzle at kBadgeFps (badgefizzle.FPS). solo_hud drives it: shown
// with the counter's flag; no swaps yet -> the badge, swaps -> the outline; the first swap while it shows plays the
// fizzle (GameFrame: BadgeFrame, wall clock), which ends on the outline.
static constexpr int kBadgeFps = 25;
static int g_badgeFrames = 0;        // Nsb panels counted on the element (0: not yet)
static int g_badgeShown = -1;        // the frame up now (-1 none)
static int g_badgeSwaps = -1;        // the swap count last seen while the badge showed (-1: none yet / hidden)
static bool g_badgePlaying = false;
static ULONGLONG g_badgeT0 = 0;
static void BadgeShow(int frame) {   // one frame, or none (-1)
    __try {
        VPANEL p = StatsPanel();
        if (!p) return;
        if (!g_badgeFrames) {
            int c = PanelChildCount(p);
            for (int i = 0; i < c; i++) { const char* n = PanelName(PanelChild(p, i)); if (n && strncmp(n, "Nsb", 3) == 0) g_badgeFrames++; }
        }
        if (frame >= g_badgeFrames) frame = g_badgeFrames - 1;
        SetByName(p, "Nsb*=0");
        if (frame >= 0) { char spec[16]; _snprintf_s(spec, sizeof(spec), _TRUNCATE, "Nsb%02d=1", frame); SetByName(p, spec); }
        g_badgeShown = frame;
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("badge: fault"); }
}
static void BadgeSet(bool show, int swaps) {
    if (!show) { g_badgePlaying = false; g_badgeSwaps = -1; BadgeShow(-1); return; }
    g_badgeFrames = 0;   // (counted again: the HUD is rebuilt per map load)
    if (g_badgePlaying) return;   // (BadgeFrame finishes it)
    if (swaps > 0 && g_badgeSwaps == 0) {
        g_badgePlaying = true; g_badgeT0 = GetTickCount64();
        Log("badge: fizzle");
        BadgeShow(0);
    } else BadgeShow(swaps > 0 ? 9999 : 0);   // (9999: the last frame, the outline)
    g_badgeSwaps = swaps;
}
static void BadgeFrame() {
    if (!g_badgePlaying) return;
    int f = (int)((GetTickCount64() - g_badgeT0) * kBadgeFps / 1000);
    if (g_badgeFrames && f >= g_badgeFrames - 1) { g_badgePlaying = false; f = 9999; }
    if (f != g_badgeShown) BadgeShow(f);
}

// The stop key held while stacking (solo_stackhold 1 / 0: commands.nut SoloStopDown / SoloStopUp): the hint's fill grows
// left to right over kStackHoldMs (the script's SOLO_STOP_HOLD_SECS), one Shb panel per step (tools/stackhud.py), and
// stays full until the script ends it (the stack emptied, or the key let go).
static constexpr ULONGLONG kStackHoldMs = 500;
static int g_holdSteps = 0;        // Shb panels counted on the element (0: not yet)
static int g_holdShown = -1;       // the step up now (-1 none)
static bool g_holdOn = false;
static ULONGLONG g_holdT0 = 0;
static void HoldShow(int step) {   // one step, or none (-1)
    __try {
        VPANEL p = StatsPanel();
        if (!p) return;
        if (!g_holdSteps) {
            int c = PanelChildCount(p);
            for (int i = 0; i < c; i++) { const char* n = PanelName(PanelChild(p, i)); if (n && strncmp(n, "Shb", 3) == 0) g_holdSteps++; }
        }
        if (step >= g_holdSteps) step = g_holdSteps - 1;
        SetByName(p, "Shb*=0");
        if (step >= 0) { char spec[16]; _snprintf_s(spec, sizeof(spec), _TRUNCATE, "Shb%02d=1", step); SetByName(p, spec); }
        g_holdShown = step;
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("stack hold: fault"); }
}
static void HoldSet(bool on) {
    g_holdSteps = 0;   // (counted again: the HUD is rebuilt per map load)
    g_holdOn = on;
    g_holdT0 = GetTickCount64();
    HoldShow(on ? 0 : -1);
}
static void HoldFrame() {
    if (!g_holdOn) return;
    int f = (int)((GetTickCount64() - g_holdT0) * (g_holdSteps ? g_holdSteps : 1) / kStackHoldMs);
    if (f != g_holdShown) HoldShow(f);
}

// The key bound to a command, as the engine names it ("n", "ALT", "MOUSE4"; null: unbound): engine.dll CEngineClient
// (VEngineClient015) slot 21 Key_LookupBinding(const char*) - "push ebp; mov ebp, esp; mov eax, [ebp+8]; push -1;
// push 0; push -1; push eax; call Key_NameForBinding" (any player's binding; a '+' command matches as it is)
static const char* KeyForBinding(const char* binding) {
    HMODULE en = GetModuleHandleA("engine.dll");
    CreateInterfaceFn ci = en ? (CreateInterfaceFn)GetProcAddress(en, "CreateInterface") : nullptr;
    void* ec = ci ? ci("VEngineClient015", nullptr) : nullptr;
    if (!ec) return nullptr;
    static const unsigned char kHead[14] = { 0x55, 0x8B, 0xEC, 0x8B, 0x45, 0x08, 0x6A, 0xFF, 0x6A, 0x00, 0x6A, 0xFF, 0x50, 0xE8 };
    __try {
        const unsigned char* fn = static_cast<const unsigned char*>((*reinterpret_cast<void***>(ec))[21]);
        if (memcmp(fn, kHead, sizeof(kHead)) != 0) return nullptr;
        return reinterpret_cast<const char*(__thiscall*)(void*, const char*)>((void*)fn)(ec, binding);
    } __except (EXCEPTION_EXECUTE_HANDLER) { return nullptr; }
}
// What a 15px key cap can hold: the name in capitals, a long one shortened (MOUSE4 -> M4, KP_5 -> K5, SHIFT -> SHF)
static std::string KeyCapText(const char* key) {
    if (!key || !*key) return "?";
    std::string k;
    for (const char* c = key; *c; c++) k += (char)toupper((unsigned char)*c);
    static const struct { const char* from; const char* to; } kShort[] = {
        { "MOUSE", "M" }, { "MWHEELUP", "WU" }, { "MWHEELDOWN", "WD" }, { "KP_", "K" }, { "SHIFT", "SHF" },
        { "RSHIFT", "SHF" }, { "CTRL", "CTL" }, { "RCTRL", "CTL" }, { "RALT", "ALT" }, { "SPACE", "SPC" },
        { "ENTER", "ENT" }, { "CAPSLOCK", "CAP" }, { "BACKSPACE", "BSP" }, { "SEMICOLON", ";" },
    };
    for (const auto& s : kShort) {
        const size_t n = strlen(s.from);
        if (k.compare(0, n, s.from) == 0 && (k.size() == n || s.from[n - 1] == '_' || isdigit((unsigned char)k[n])))
            return s.to + k.substr(n);
    }
    return k.size() > 3 ? k.substr(0, 3) : k;
}
static void LabelSetText(void* lbl, const char* text) {   // vgui::Label::SetText = +0x2E0 (as HudLabel)
    __try { VCall<const char*>(lbl, 0x2E0, text); } __except (EXCEPTION_EXECUTE_HANDLER) { Log("stack hud: key label fault"); }
}
// The hint row's key caps take the keys the player bound (the .res holds the default letters N and B). The element
// loads its .res again in its ApplySchemeSettings (client.dll CHUDChallengeStats, LoadControlSettings at vtable
// +0x2DC), which puts N and B back: a hidden panel applies its scheme only when it first shows, so a text written
// with the first show was undone at once. So while the caps show they are written again now and then (StackKeysFrame).
static bool g_stackKeys = false;       // the box shows a key cap (the last solo_stackhud)
static ULONGLONG g_stackKeysAt = 0;    // the next rewrite
static bool g_stackKeysFailLogged = false;
static void StackKeyLabels(VPANEL panel) {
    const char* stackKey = KeyForBinding("solo_stack");
    const char* stopKey = KeyForBinding("+solo_stop");
    const std::string stack = KeyCapText(stackKey);
    const std::string stop = KeyCapText(stopKey);
    const struct { const char* name; const std::string* text; } labels[] = {
        { "SkHintCdN", &stack }, { "SkHintKeyB", &stop }, { "SkRunKeyB", &stop },
    };
    // the caps are the element's last children (#1328.. of ~1356, after every icon): looked up among all of them, not
    // through FindPanel (it stops at 400 children)
    VPANEL found[3] = { 0, 0, 0 };
    const int c = PanelChildCount(panel);
    for (int i = c - 1; i >= 0; i--) {
        VPANEL ch = PanelChild(panel, i);
        const char* n = PanelName(ch);
        if (!n) continue;
        for (int k = 0; k < 3; k++) if (!found[k] && strcmp(n, labels[k].name) == 0) found[k] = ch;
        if (found[0] && found[1] && found[2]) break;
    }
    bool ok = true;
    for (int k = 0; k < 3; k++) {
        const auto& l = labels[k];
        VPANEL ch = found[k];
        void* lbl = ch ? PanelObject(ch, ".?AVLabel@vgui@@") : nullptr;
        if (lbl) LabelSetText(lbl, l.text->c_str());
        else if (!g_stackKeysFailLogged) { Log((std::string("stack hud: key cap ") + l.name + (ch ? " is not a Label" : " not found")).c_str()); ok = false; }
    }
    if (!stackKey || !stopKey) {
        if (!g_stackKeysFailLogged) Log((std::string("stack hud: key lookup ") + (stackKey ? stackKey : "-") + " / " + (stopKey ? stopKey : "-")).c_str());
        ok = false;
    }
    if (!ok) g_stackKeysFailLogged = true;
}
static void StackKeysFrame() {
    if (!g_stackOn || !g_stackKeys || !g_stackPanel) return;
    const ULONGLONG now = GetTickCount64();
    if (now < g_stackKeysAt) return;
    g_stackKeysAt = now + 200;
    __try { StackKeyLabels(g_stackPanel); } __except (EXCEPTION_EXECUTE_HANDLER) { g_stackKeys = false; Log("stack hud: key cap fault"); }
}

// solo_stackhud <on 0|1> <name>=<0|1> ...
static bool StackHud(const CCommand& args) {
    if (!IPanelOk()) { Log("stack hud: no IPanel / engine vgui"); return false; }
    __try {
        g_stackPanel = StatsPanel();
        if (!g_stackPanel) { Log("stack hud: ChallengeStats panel not found"); return false; }
        bool keys = false;
        for (int a = 2; a < args.argc; a++) {
            SetByName(g_stackPanel, args.argv[a]);
            if (strncmp(args.argv[a], "SkHintCdN=1", 11) == 0 || strncmp(args.argv[a], "SkRunKeyB=1", 11) == 0) keys = true;
        }
        g_stackKeys = keys;
        g_stackKeysAt = GetTickCount64() + 200;
        if (keys) StackKeyLabels(g_stackPanel);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("stack hud: fault"); return false; }
}

// ---- the ping menu's wait while stacking: the mouse wheel sets its seconds (1..9) ----
// client.dll (portal2\radialmenu.cpp / radialbutton.cpp, read in the disassembly):
//   CRadialMenu (the HUD element; its EditablePanel part at +0x38): the 9 CRadialButton* at +0x1C4, the armed one's
//   index at +0x1E8 (9: none). SetArmedButton(int) (SIG_RadialArm, thiscall, ret 4) runs whenever the cursor moves onto
//   another wedge. A button's command: vfunc 0x3F8 -> KeyValues "Command", KeyValues::GetString (SIG_KeyValuesGetString,
//   "command"); its icon: CRadialButton::SetImage(const char*) (SIG_RadialButtonSetImage; the ImagePanel at +0x2AC, like
//   the menu's "icon" key).
//   The wheel: while the menu is up the wheel does not reach its vgui panels (OnMouseWheeled never ran) - it goes on
//   as a key to the bindings (MWHEELUP/MWHEELDOWN, often +jump). So it is taken where the engine hands keys to the
//   client: CHLClient::IN_KeyEvent(int down, ButtonCode_t, const char* binding), slot 20 of the vtable of its interface
//   "VClient016" (a jump to CInput::KeyEvent; 0 = swallowed). MOUSE_WHEEL_UP 112 / DOWN 113 (MOUSE_LEFT is 107, as the
//   menu's own OnMouseReleased compares). Taken only while stacking, the menu is up and its armed wedge is the wait;
//   anything else goes on as before.
static const unsigned char kRadialArmOriginal[] = { 0x55, 0x8B, 0xEC, 0x53, 0x56 };   // push ebp; mov ebp,esp; push ebx; push esi
static constexpr int kInKeyEventSlot = 20, kWheelUp = 112, kWheelDown = 113;
static char* g_waitClient = nullptr;   // client.dll once the wheel is in (null: not installed)
static char* g_radialArm = nullptr;    // SetArmedButton
static void** g_keyEventSlot = nullptr;   // the client interface's IN_KeyEvent slot
static void* g_keyEventOrig = nullptr;    // and what it held
static char* g_kvGetString = nullptr;     // KeyValues::GetString
static char* g_setImageFn = nullptr;      // CRadialButton::SetImage
static unsigned char* g_armTramp = nullptr;
static char* g_radialMenu = nullptr;   // the CRadialMenu last armed
static bool g_wheelHint = false;

static const char* RadialArmedCommand(char* menu) {
    int armed = *reinterpret_cast<int*>(menu + 0x1E8);
    if (armed < 0 || armed >= 9) return nullptr;
    char* button = *reinterpret_cast<char**>(menu + 0x1C4 + 4 * armed);
    if (!button) return nullptr;
    typedef void*(__thiscall * GetCommand)(void*);
    void* kv = (*reinterpret_cast<GetCommand**>(button))[0x3F8 / 4](button);
    if (!kv) return nullptr;
    typedef const char*(__thiscall * GetString)(void*, const char*, const char*);
    return reinterpret_cast<GetString>(g_kvGetString)(kv, "command", "");
}
static bool RadialOnWait(char* menu) {
    if (!menu || !g_stackStacking) return false;
    const char* c = RadialArmedCommand(menu);
    return c && strcmp(c, "countdown") == 0;
}
// a button's command ("" when it has none)
static const char* RadialButtonCommand(char* button) {
    if (!button) return "";
    typedef void*(__thiscall * GetCommand)(void*);
    void* kv = (*reinterpret_cast<GetCommand**>(button))[0x3F8 / 4](button);
    if (!kv) return "";
    typedef const char*(__thiscall * GetString)(void*, const char*, const char*);
    const char* c = reinterpret_cast<GetString>(g_kvGetString)(kv, "command", "");
    return c ? c : "";
}
// while stacking the wait wedge shows its seconds (the game's countdown_1..3, ours 4..9: tools/stackhud.py) - armed
// or not, so the menu opens with countdown_3 already up rather than the stopwatch until the cursor gets there
static void RadialShowWait(char* menu) {
    char icon[64];
    if (g_waitSecs <= 3) _snprintf_s(icon, sizeof(icon), _TRUNCATE, "hud/commands/countdown_%d", g_waitSecs);
    else _snprintf_s(icon, sizeof(icon), _TRUNCATE, "solo/countdown_%d", g_waitSecs);
    typedef void(__thiscall * SetImage)(void*, const char*);
    for (int i = 0; i < 9; i++) {
        char* button = *reinterpret_cast<char**>(menu + 0x1C4 + 4 * i);
        if (button && strcmp(RadialButtonCommand(button), "countdown") == 0)
            reinterpret_cast<SetImage>(g_setImageFn)(button, icon);
    }
}
// outside stack mode the same wedge is "follow", or "stop following" while the bot follows (radialmenu_solo.txt's icon is
// follow's; put here after stacking showed its seconds)
static void RadialShowFollow(char* menu) {
    typedef void(__thiscall * SetImage)(void*, const char*);
    for (int i = 0; i < 9; i++) {
        char* button = *reinterpret_cast<char**>(menu + 0x1C4 + 4 * i);
        if (button && strcmp(RadialButtonCommand(button), "countdown") == 0)
            reinterpret_cast<SetImage>(g_setImageFn)(button, RadialFollowIcon());
    }
}
static void WheelHint(bool on) {
    if (on == g_wheelHint) return;
    g_wheelHint = on;
    if (!g_stackPanel || !IPanelOk()) return;
    // over the box that is up (the taller one reaches higher)
    const char* bg = g_stackTall ? (on ? "SkUWheelBg=1" : "SkUWheelBg=0") : (on ? "SkWheelBg=1" : "SkWheelBg=0");
    const char* tx = g_stackTall ? (on ? "SkUWheel=1" : "SkUWheel=0") : (on ? "SkWheel=1" : "SkWheel=0");
    SetByName(g_stackPanel, bg);
    SetByName(g_stackPanel, tx);
}
static void __fastcall RadialArmHook(char* menu, void*, int dir) {
    reinterpret_cast<void(__thiscall*)(void*, int)>(g_armTramp)(menu, dir);
    __try {
        g_radialMenu = menu;
        if (g_stackStacking) RadialShowWait(menu);
        else RadialShowFollow(menu);
        WheelHint(RadialOnWait(menu));
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("wait wheel: arm fault"); }
}
// the menu is up: its panel, found by name under the client root (kept while the name still matches - the HUD is
// rebuilt per map), shown or hidden (vgui IPanel IsVisible)
static const char kRadialPanelName[] = "RadialMenu";
static VPANEL g_radialPanel = 0;
static bool g_radialNameWarned = false;
static bool RadialMenuOpen(char*) {
    if (!IPanelOk()) return false;
    const char* n = g_radialPanel ? PanelName(g_radialPanel) : nullptr;
    if (!n || strcmp(n, kRadialPanelName) != 0) {
        VPANEL root = ClientRoot();
        g_radialPanel = root ? FindPanel(root, kRadialPanelName, 6) : 0;
        if (!g_radialPanel) {
            if (!g_radialNameWarned) { g_radialNameWarned = true; Log("wait wheel: RadialMenu panel not found"); }
            return false;
        }
    }
    return IPanelCall<bool>(15, g_radialPanel);
}
// the script redraws the box now and then ("Sk*=0" first): the hint again while the open menu still points at the wait
static void WaitHintAgain() {
    if (!g_waitClient || !g_radialMenu || !g_stackStacking) return;
    __try {
        if (RadialOnWait(g_radialMenu) && RadialMenuOpen(g_radialMenu)) WheelHint(true);
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("wait wheel: hint fault"); }
}
// one wheel step on the wait (up +1, down -1): true when it was taken. Only a step that changes the seconds is logged
// (every wheel event used to be, and it filled the bug reports).
static bool WheelStep(bool up) {
    bool take = false;
    __try {
        take = g_radialMenu && RadialOnWait(g_radialMenu) && RadialMenuOpen(g_radialMenu);
        if (take) {
            int s = g_waitSecs + (up ? 1 : -1);
            s = s < 1 ? 1 : (s > 9 ? 9 : s);
            if (s != g_waitSecs) {
                char m[64]; _snprintf_s(m, sizeof(m), _TRUNCATE, "wait wheel: %d s", s); Log(m);
            }
            g_waitSecs = s;
            RadialShowWait(g_radialMenu);
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("wait wheel: step fault"); take = false; }
    return take;
}
// (1) the key the engine hands to the client (when vgui did not take it)
static bool g_wheelTaken[2] = { false, false };   // the press was taken: so is its release
static int __fastcall WheelKeyEvent(void* self, void*, int down, int code, const char* binding) {
    if (code == kWheelUp || code == kWheelDown) {
        bool& taken = g_wheelTaken[code == kWheelDown];
        if (!down && taken) { taken = false; return 0; }
        if (down && WheelStep(code == kWheelUp)) { taken = true; return 0; }
    }
    typedef int(__thiscall * KeyEvent)(void*, int, int, const char*);
    return reinterpret_cast<KeyEvent>(g_keyEventOrig)(self, down, code, binding);
}
// (2) vgui's turn, before the client's: IInputInternal::InternalMouseWheeled(int delta) (vgui2.dll CInputSystem, slot
// 73 of its vtable, SIG_VguiMouseWheeled: posts "MouseWheeled" to the panel under the mouse and returns true - the engine
// then stops)
static constexpr int kVguiWheelSlot = 73;
static void* g_vguiInput = nullptr;
static char* g_vguiWheelOrig = nullptr;
static bool __fastcall WheelVgui(void* self, void*, int delta) {
    if (delta != 0 && WheelStep(delta > 0)) return true;
    typedef bool(__thiscall * Wheeled)(void*, int);
    return reinterpret_cast<Wheeled>(g_vguiWheelOrig)(self, delta);
}
static void PatchVguiWheel() {
    if (g_vguiInput) return;
    HMODULE vg = GetModuleHandleA("vgui2.dll");
    CreateInterfaceFn ci = vg ? (CreateInterfaceFn)GetProcAddress(vg, "CreateInterface") : nullptr;
    void* in = ci ? ci("VGUI_InputInternal001", nullptr) : nullptr;
    if (!in) { Log("wait wheel: no VGUI_InputInternal001"); return; }
    char* slot = reinterpret_cast<char*>(*reinterpret_cast<void***>(in) + kVguiWheelSlot);
    char* orig = Sig(SIG_VguiMouseWheeled);
    if (!orig || !HudBytes(slot, reinterpret_cast<unsigned char*>(&orig), 4)) { Log("wait wheel: vgui2.dll differs, no vgui wheel"); return; }
    g_vguiWheelOrig = orig;
    void* h = reinterpret_cast<void*>(&WheelVgui);
    if (!HudWrite(slot, reinterpret_cast<unsigned char*>(&h), 4)) return;
    g_vguiInput = in;
    Log("wait wheel: vgui wheel installed");
}
static void UnpatchVguiWheel() {
    if (!g_vguiInput) return;
    void* orig = g_vguiWheelOrig;
    HudWrite(reinterpret_cast<char*>(*reinterpret_cast<void***>(g_vguiInput) + kVguiWheelSlot), reinterpret_cast<unsigned char*>(&orig), 4);
    g_vguiInput = nullptr;
}
static void PatchWaitWheel() {
    if (g_waitClient) return;
    HMODULE cl = GetModuleHandleA("client.dll");
    if (!cl) return;
    char* client = reinterpret_cast<char*>(cl);
    CreateInterfaceFn ci = (CreateInterfaceFn)GetProcAddress(cl, "CreateInterface");
    void* hl = ci ? ci("VClient016", nullptr) : nullptr;
    char* arm = Sig(SIG_RadialArm);
    char* getString = Sig(SIG_KeyValuesGetString);
    char* setImage = Sig(SIG_RadialButtonSetImage);
    void** slot = hl ? *reinterpret_cast<void***>(hl) + kInKeyEventSlot : nullptr;
    if (!arm || !getString || !setImage || !slot || !HudBytes(arm, kRadialArmOriginal, sizeof(kRadialArmOriginal))) {
        Log("wait wheel: client.dll differs, no wheel");
        return;
    }
    if (!g_armTramp) {
        g_armTramp = ExecAlloc(16);
        if (!g_armTramp) return;
    }
    ExecOpen(g_armTramp, 16);
    g_radialArm = arm;
    g_kvGetString = getString;
    g_setImageFn = setImage;
    g_keyEventSlot = slot;
    g_keyEventOrig = *slot;
    g_waitClient = client;
    memcpy(g_armTramp, kRadialArmOriginal, 5);
    g_armTramp[5] = 0xE9;
    unsigned rel = reinterpret_cast<unsigned>(arm + 5) - reinterpret_cast<unsigned>(g_armTramp + 10);
    memcpy(g_armTramp + 6, &rel, 4);
    ExecSeal(g_armTramp, 16);
    unsigned char jmp[5] = { 0xE9 };
    rel = reinterpret_cast<unsigned>(&RadialArmHook) - reinterpret_cast<unsigned>(arm + 5);
    memcpy(jmp + 1, &rel, 4);
    void* kh = reinterpret_cast<void*>(&WheelKeyEvent);
    HudWrite(reinterpret_cast<char*>(slot), reinterpret_cast<unsigned char*>(&kh), 4);
    HudWrite(arm, jmp, 5);
    Log("wait wheel: installed");
    PatchVguiWheel();
}
static void UnpatchWaitWheel() {
    if (!g_waitClient) return;
    UnpatchVguiWheel();
    HudWrite(g_radialArm, kRadialArmOriginal, sizeof(kRadialArmOriginal));
    HudWrite(reinterpret_cast<char*>(g_keyEventSlot), reinterpret_cast<unsigned char*>(&g_keyEventOrig), 4);
    g_waitClient = nullptr;
    g_radialMenu = nullptr;
}
// solo_waitwheel: the state, for tests (menu up, armed wedge, seconds)
static void WaitWheelState() {
    char line[200];
    int armed = -1, open = -1;
    const char* cmd = nullptr;
    __try {
        if (g_radialMenu) {
            armed = *reinterpret_cast<int*>(g_radialMenu + 0x1E8);
            open = RadialMenuOpen(g_radialMenu) ? 1 : 0;
            cmd = RadialArmedCommand(g_radialMenu);
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { open = -2; }
    _snprintf_s(line, sizeof(line), _TRUNCATE, "echo [SOLO-WHEEL] menu=%d open=%d armed=%d cmd=%s secs=%d stacking=%d\n",
        g_radialMenu ? 1 : 0, open, armed, cmd ? cmd : "-", g_waitSecs, g_stackStacking ? 1 : 0);
    ServerCommand(line);
}

// ---- native movement input for the bot ----
// Key commands sent to split-screen slot 2 (cmd2 +forward) set its buttons but the client leaves the movement axes at 0
// (the keyboard belongs to slot 1), so the bot never walks from them. Instead the server-side usercmd of the bot gets
// the move a held key would produce, right before CPlayerMove::SetupMove copies it into the movement data - from there
// on the engine's own movement code (speed paint, ramps, air control, portal funnelling) runs exactly as for a player.
//   solo_botinput <player ent> <forward> <side> <seconds>   (forward/side as cl_forwardspeed: 175 = key held; 0 0 = off)
// Checked in server.dll: CPlayerMove::SetupMove(player, ucmd, helper, move) (SIG_SetupMove, ret 10h) copies
// ucmd+0x18/+0x1C/+0x20 (forward/side/up move) to move+0x2C/+0x30/+0x34 and ucmd+0x24 (buttons) to move+0x24. The live
// player-move object is Portal's subclass, whose SetupMove calls the base one directly and then
// reads the same ucmd again (the call: SIG_SetupMoveCall) - so that call is redirected here and the ucmd is changed
// before both read it.
static char* g_setupMoveCall = nullptr;   // the patched call instruction (E8 rel32)
static void* g_setupMoveOrig = nullptr;
static int g_botInputEnt = 0;
static float g_botInputFwd = 0.0f, g_botInputSide = 0.0f;
// The duration is counted in server ticks (GameFrame runs once per simulated tick), not wall-clock time, so it holds
// the same game time under host_timescale (tests run sped up).
static unsigned g_serverTicks = 0;
static unsigned g_botInputUntil = 0;
static int g_botInputHits = 0;
// solo_botdrive extras: buttons OR-ed into the usercmd (IN_JUMP 2, IN_DUCK 4 - the movement code reads them from the
// move data, so a jump goes through the engine's own CheckJumpButton), and the move's view angles (ucmd+0x0C pitch,
// +0x10 yaw): the direction forward/side are taken in - inside a funnel only "look that way + forward" moves the body.
static int g_botInputButtons = 0;
static bool g_botInputAngOn = false;
static bool g_botInputWorld = false;   // forward/side are a world-frame (x, y) wish (pitch arg 998)
static float g_botInputPitch = 0.0f, g_botInputYaw = 0.0f;

typedef void(__thiscall* SetupMoveFn)(void*, void*, char*, void*, char*);
static void __fastcall HookSetupMove(void* self, void* /*edx*/, void* player, char* ucmd, void* helper, char* move) {
    if (g_botInputEnt > 0 && ucmd && HandleIs(player, g_botInputEnt)) {
        if ((int)(g_serverTicks - g_botInputUntil) > 0) g_botInputEnt = 0;
        else __try {
            const int IN_FORWARD = 1 << 3, IN_BACK = 1 << 4, IN_MOVELEFT = 1 << 9, IN_MOVERIGHT = 1 << 10;
            float fwd = g_botInputFwd, side = g_botInputSide;
            if (g_botInputWorld) {
                // world-frame wish (x, y): split along this usercmd's own view yaw, so the head is left where it looks
                float yaw = *reinterpret_cast<float*>(ucmd + 0x10) * 3.14159265f / 180.0f, c = cosf(yaw), s = sinf(yaw);
                fwd = g_botInputFwd * c + g_botInputSide * s;
                side = g_botInputFwd * s - g_botInputSide * c;
            }
            *reinterpret_cast<float*>(ucmd + 0x18) = fwd;
            *reinterpret_cast<float*>(ucmd + 0x1C) = side;
            int& buttons = *reinterpret_cast<int*>(ucmd + 0x24);
            buttons &= ~(IN_FORWARD | IN_BACK | IN_MOVELEFT | IN_MOVERIGHT);
            if (fwd > 0.5f) buttons |= IN_FORWARD; else if (fwd < -0.5f) buttons |= IN_BACK;
            if (side > 0.5f) buttons |= IN_MOVERIGHT; else if (side < -0.5f) buttons |= IN_MOVELEFT;
            buttons |= g_botInputButtons;
            if (g_botInputAngOn) {
                *reinterpret_cast<float*>(ucmd + 0x0C) = g_botInputPitch;
                *reinterpret_cast<float*>(ucmd + 0x10) = g_botInputYaw;
            }
            // The player keeps copies of this command made before it ran (the last command - what a funnel reads the
            // forward key from: the bot did not move in one at all with only this ucmd changed). Find them in the player
            // object by command_number + tick_count and give them the same move.
            // The copy sits at a fixed offset (player+0xE0C in this build): once found it is used directly. The old
            // scan read on to player+0x6000 every tick - past the end of the object, and when the heap page after it
            // was not mapped that read faulted: the __except below then dropped the input after a single tick, every
            // tick, so the bot only moved on the ticks right after the script re-sent its drive (a stutter, ~60 u/s).
            {
                static int s_copyOff = 0;
                char* pl = reinterpret_cast<char*>(player);
                int cn = *reinterpret_cast<int*>(ucmd + 4), tc = *reinterpret_cast<int*>(ucmd + 8);
                int off = 0;
                // (a command with no number yet would match any two zeros in the object: none then)
                if (cn <= 0) {}
                else if (s_copyOff && *reinterpret_cast<int*>(pl + s_copyOff) == cn && *reinterpret_cast<int*>(pl + s_copyOff + 4) == tc)
                    off = s_copyOff;
                else __try {
                    for (int o = 0x20; o < 0x6000; o += 4) {
                        if (pl + o - 4 == ucmd || *reinterpret_cast<int*>(pl + o) != cn || *reinterpret_cast<int*>(pl + o + 4) != tc) continue;
                        off = o; s_copyOff = o;
                        break;
                    }
                } __except (EXCEPTION_EXECUTE_HANDLER) { /* ran off the object: no copy this tick, the input stays */ }
                if (off) {
                    char* c = pl + off - 4;   // copy's start (vtable slot before command_number)
                    if (g_botInputAngOn) {
                        *reinterpret_cast<float*>(c + 0x0C) = g_botInputPitch;
                        *reinterpret_cast<float*>(c + 0x10) = g_botInputYaw;
                    }
                    *reinterpret_cast<float*>(c + 0x18) = fwd;
                    *reinterpret_cast<float*>(c + 0x1C) = side;
                    *reinterpret_cast<int*>(c + 0x24) = buttons;
                    if (g_botInputHits == 0) { char line[96]; _snprintf_s(line, sizeof(line), _TRUNCATE, "bot input: command copy at player+0x%X", off - 4); Log(line); }
                }
            }
            if (++g_botInputHits == 1) Log("bot input: first usercmd overridden");
        } __except (EXCEPTION_EXECUTE_HANDLER) { g_botInputEnt = 0; }
    }
    reinterpret_cast<SetupMoveFn>(g_setupMoveOrig)(self, player, ucmd, helper, move);
}

static bool HookBotInput() {
    if (g_setupMoveCall) return true;
    if (!GetModuleHandleA("server.dll")) { Log("bot input: server.dll missing"); return false; }
    char* call = Sig(SIG_SetupMoveCall);
    char* setupMove = Sig(SIG_SetupMove);
    __try {
        if (!call || !setupMove || memcmp(call - 2, "\x8b\xcf\xe8", 3) != 0 || RelTarget(call + 1) != setupMove) {
            Log("bot input: SetupMove call not where expected - native bot input off");
            return false;
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("bot input: code unreadable"); return false; }
    g_setupMoveOrig = setupMove;
    int rel = static_cast<int>(reinterpret_cast<char*>(&HookSetupMove) - (call + 5));
    if (!HudWrite(call + 1, reinterpret_cast<const unsigned char*>(&rel), 4)) { Log("bot input: patch failed"); return false; }
    g_setupMoveCall = call;
    Log("bot input hook installed");
    return true;
}
static void UnhookBotInput() {
    if (!g_setupMoveCall) return;
    int rel = static_cast<int>(reinterpret_cast<char*>(g_setupMoveOrig) - (g_setupMoveCall + 5));
    HudWrite(g_setupMoveCall + 1, reinterpret_cast<const unsigned char*>(&rel), 4);
    g_setupMoveCall = nullptr;
}

// ---- split-screen sound: only the human's ears ----
// Split screen mixes sound for both slots, so the human (slot 1, entity 1) heard what only the bot's player would hear
// in real co-op. Two places, both in engine.dll:
//  1. Who a sound is for. IEngineSoundClient003 / IEngineSoundServer003 (CEngineSoundClient / CEngineSoundServer, same
//     vtable layout, checked in the disassembly): slot 5 EmitSound(filter, ent, chan, entry, hash, sample, volume,
//     soundlevel, seed, flags, pitch, origin, dir, origins, update, time, speaker) - ret 44h, 17 args; slot 6 (the float
//     attenuation one) converts and calls slot 5 through the vtable; slot 7 EmitSentenceByIndex - ret 3Ch, 15 args; a
//     "!sentence" in slot 5 also goes through slot 7 by the vtable. The client one plays a sound only when the active
//     slot's player (GetLocalClient(-1)+0xD8, the player slot, +1) is a recipient, so the bot slot's local sounds (its
//     own client-predicted steps and gun, pain, gel and funnel sounds - CLocalPlayerFilter while slot 2 runs) played for
//     the human too. A filter (IRecipientFilter: 3 GetRecipientCount, 4 GetRecipientIndex) without entity 1 is now
//     dropped - on the server too (a sound sent only to the bot). The human is always entity 1 (the swap trades the
//     characters, not the clients), so after a swap the sounds follow the human as P-Body the same way.
//  2. Where the ears are. S_Update(CAudioState*) (SIG_SoundUpdateCall) copies each valid slot's origin/angles from the
//     state (28 bytes per slot: origin, angles, underwater; 2 slots) into its listener list, and a channel is
//     spatialized for its loudest listener - so everything near the bot sounded as if the human stood there. The call
//     gets a copy of the state with slot 2 = slot 1: both listeners are the human's.
// The hooks are in for the whole game run (the mixer runs on its own thread: no code is rewritten under it mid-game), but
// each one does the game's own thing unless solo play is on (g_soloActive): in single player, an ordinary co-op game
// (entity 1 is only the host there - a friend's sounds are not for entity 1) and a friend's game they work as before.
typedef int(__thiscall* SndEmit17Fn)(void*, void*, unsigned, unsigned, unsigned, unsigned, unsigned, unsigned, unsigned,
                                     unsigned, unsigned, unsigned, unsigned, unsigned, unsigned, unsigned, unsigned, unsigned);
typedef int(__thiscall* SndEmit15Fn)(void*, void*, unsigned, unsigned, unsigned, unsigned, unsigned, unsigned, unsigned,
                                     unsigned, unsigned, unsigned, unsigned, unsigned, unsigned, unsigned);
static void** g_sndVt[2] = {};          // 0 client, 1 server
static void* g_sndOrig[2][2] = {};      // [iface][0 slot 5, 1 slot 7]
static int g_sndDropped = 0;

static bool SndForHuman(void* filter) {
    __try {
        void** vt = *reinterpret_cast<void***>(filter);
        const int n = reinterpret_cast<int(__thiscall*)(void*)>(vt[3])(filter);
        if (n <= 0) return true;   // nobody: the engine's own business
        for (int i = 0; i < n; i++)
            if (reinterpret_cast<int(__thiscall*)(void*, int)>(vt[4])(filter, i) == 1) return true;
        return false;
    } __except (EXCEPTION_EXECUTE_HANDLER) { return true; }
}
static void SndDropLog(int iface, unsigned sample) {
    if (++g_sndDropped > 3) return;
    char s[64] = "?";
    __try { if (sample) strncpy_s(s, reinterpret_cast<const char*>(sample), _TRUNCATE); } __except (EXCEPTION_EXECUTE_HANDLER) {}
    char line[128];
    _snprintf_s(line, sizeof(line), _TRUNCATE, "sound: %s sound only for the bot dropped (%s)", iface ? "server" : "client", s);
    Log(line);
}
template <int I>
static int __fastcall SndEmitHook(void* self, void*, void* filter, unsigned a1, unsigned a2, unsigned a3, unsigned a4,
                                  unsigned a5, unsigned a6, unsigned a7, unsigned a8, unsigned a9, unsigned a10,
                                  unsigned a11, unsigned a12, unsigned a13, unsigned a14, unsigned a15, unsigned a16) {
    if (g_soloActive && !SndForHuman(filter)) { SndDropLog(I, a5); return I ? -1 : 0; }
    return reinterpret_cast<SndEmit17Fn>(g_sndOrig[I][0])(self, filter, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11,
                                                           a12, a13, a14, a15, a16);
}
template <int I>
static int __fastcall SndSentenceHook(void* self, void*, void* filter, unsigned a1, unsigned a2, unsigned a3, unsigned a4,
                                      unsigned a5, unsigned a6, unsigned a7, unsigned a8, unsigned a9, unsigned a10,
                                      unsigned a11, unsigned a12, unsigned a13, unsigned a14) {
    if (g_soloActive && !SndForHuman(filter)) { SndDropLog(I, 0); return I ? -1 : 0; }
    return reinterpret_cast<SndEmit15Fn>(g_sndOrig[I][1])(self, filter, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11,
                                                           a12, a13, a14);
}
static bool SndSetSlot(void** vt, int slot, void* fn) {
    DWORD old;
    if (!VirtualProtect(&vt[slot], sizeof(void*), PAGE_EXECUTE_READWRITE, &old)) return false;
    vt[slot] = fn;
    VirtualProtect(&vt[slot], sizeof(void*), old, &old);
    return true;
}

static char* g_sndUpdateCall = nullptr;   // the patched call (E8 rel32)
static void* g_sndUpdateOrig = nullptr;
static unsigned char g_sndState[56];     // the copy S_Update gets (it may be read after the call: kept static)
static void __cdecl HookSoundUpdate(unsigned char* state) {
    if (state && g_soloActive) __try {
        memcpy(g_sndState, state, 56);
        memcpy(g_sndState + 28, g_sndState, 28);
        state = g_sndState;
    } __except (EXCEPTION_EXECUTE_HANDLER) {}
    reinterpret_cast<void(__cdecl*)(unsigned char*)>(g_sndUpdateOrig)(state);
}

// 3. Whose sound is "my own". CEngineSoundServices (the sound system's view of the client) slot 9 IsPlayer(source)
//    says whether a sound source is a local player - true for any valid split-screen slot's player - and slot 5
//    GetViewEntity(slot) gives a slot's view entity. A sound from the listener's own player or view entity is not
//    spatialized (it plays at the listener, full volume), so the bot's footsteps (source 2) sounded the same at any
//    distance. Both are detoured (jmp at the entry, SIG_SoundIsPlayer / SIG_SoundViewEntity): only entity 1 is "the
//    player", and slot 2's view entity is slot 1's.
//    Outside solo play both go to the game's own code: a trampoline holds each entry's first whole instructions (IsPlayer
//    "push ebp; mov ebp, esp; mov ecx, [abs]" 9 bytes, GetViewEntity "push ebp; mov ebp, esp; mov eax, [ebp+8]" 6 bytes,
//    both as their signatures read them - no relative operand) and jumps back past them.
static char* g_sndDetour[2] = {};
static unsigned char g_sndDetourOrig[2][5];
static unsigned char* g_sndTramp[2] = {};   // the game's own function: its first bytes, then jmp back
static const int kSndTrampLen[2] = { 9, 6 };
typedef char*(__cdecl* SndLocalClientFn)(int);
static SndLocalClientFn g_sndLocalClient = nullptr;
static bool __fastcall SndIsPlayerHook(void* self, void*, int source) {
    if (!g_soloActive) return reinterpret_cast<bool(__thiscall*)(void*, int)>(g_sndTramp[0])(self, source);
    return source == 1;
}
static int __fastcall SndViewEntityHook(void* self, void*, int slot) {
    if (!g_soloActive) return reinterpret_cast<int(__thiscall*)(void*, int)>(g_sndTramp[1])(self, slot);
    __try { return *reinterpret_cast<int*>(g_sndLocalClient(0) + 0xD4); } __except (EXCEPTION_EXECUTE_HANDLER) { return 1; }
}
static bool SndDetour(int i, char* at, void* to) {
    if (!at || g_sndDetour[i]) return g_sndDetour[i] != nullptr;
    if (!g_sndTramp[i]) {
        unsigned char* t = ExecAlloc(32);
        if (!t) return false;
        const int n = kSndTrampLen[i];
        memcpy(t, at, n);
        t[n] = 0xE9;
        const int back = static_cast<int>((at + n) - reinterpret_cast<char*>(t + n + 5));
        memcpy(t + n + 1, &back, 4);
        ExecSeal(t, 32);
        g_sndTramp[i] = t;
    }
    memcpy(g_sndDetourOrig[i], at, 5);
    unsigned char jmp[5] = { 0xE9 };
    const int rel = static_cast<int>(reinterpret_cast<char*>(to) - (at + 5));
    memcpy(jmp + 1, &rel, 4);
    if (!HudWrite(at, jmp, 5)) return false;
    g_sndDetour[i] = at;
    return true;
}

static void HookSound() {
    HMODULE en = GetModuleHandleA("engine.dll");
    CreateInterfaceFn ci = en ? (CreateInterfaceFn)GetProcAddress(en, "CreateInterface") : nullptr;
    static const char* const names[2] = { "IEngineSoundClient003", "IEngineSoundServer003" };
    void* const emit[2] = { reinterpret_cast<void*>(&SndEmitHook<0>), reinterpret_cast<void*>(&SndEmitHook<1>) };
    void* const sentence[2] = { reinterpret_cast<void*>(&SndSentenceHook<0>), reinterpret_cast<void*>(&SndSentenceHook<1>) };
    for (int i = 0; i < 2; i++) {
        if (g_sndVt[i]) continue;
        void* snd = ci ? ci(names[i], nullptr) : nullptr;
        if (!snd) { Log(i ? "sound: no IEngineSoundServer003 - bot-only sounds stay audible" : "sound: no IEngineSoundClient003 - bot-only sounds stay audible"); continue; }
        void** vt = *reinterpret_cast<void***>(snd);
        g_sndOrig[i][0] = vt[5];
        g_sndOrig[i][1] = vt[7];
        if (!SndSetSlot(vt, 5, emit[i]) || !SndSetSlot(vt, 7, sentence[i])) { SndSetSlot(vt, 5, g_sndOrig[i][0]); Log("sound: vtable patch failed"); continue; }
        g_sndVt[i] = vt;
    }
    if (!g_sndUpdateCall) {
        char* call = Sig(SIG_SoundUpdateCall);
        if (call && *reinterpret_cast<unsigned char*>(call) == 0xE8) {
            g_sndUpdateOrig = RelTarget(call + 1);
            int rel = static_cast<int>(reinterpret_cast<char*>(&HookSoundUpdate) - (call + 5));
            if (HudWrite(call + 1, reinterpret_cast<const unsigned char*>(&rel), 4)) g_sndUpdateCall = call;
        }
        if (!g_sndUpdateCall) Log("sound: S_Update call not found - the bot's ears stay on");
    }
    {
        bool ok = SndDetour(0, Sig(SIG_SoundIsPlayer), reinterpret_cast<void*>(&SndIsPlayerHook));
        char* ve = Sig(SIG_SoundViewEntity);
        if (ve && !g_sndDetour[1]) {
            // GetLocalClient(slot) is its first call; the second must be the 6-byte view entity getter (mov eax, [ecx+0D4h])
            char* getter = RelTarget(ve + 18);
            static const unsigned char kGetter[7] = { 0x8B, 0x81, 0xD4, 0x00, 0x00, 0x00, 0xC3 };
            if (memcmp(getter, kGetter, sizeof(kGetter)) == 0) {
                g_sndLocalClient = reinterpret_cast<SndLocalClientFn>(RelTarget(ve + 8));
                ok = SndDetour(1, ve, reinterpret_cast<void*>(&SndViewEntityHook)) && ok;
            } else ok = false;
        } else if (!ve) ok = false;
        if (!ok) Log("sound: sound services not patched - the bot's own sounds stay at full volume");
    }
    if (g_sndVt[0] && g_sndVt[1] && g_sndUpdateCall && g_sndDetour[0] && g_sndDetour[1]) Log("sound: only the human's ears hear the world");
}
static void UnhookSound() {
    for (int i = 0; i < 2; i++)
        if (g_sndDetour[i]) { HudWrite(g_sndDetour[i], g_sndDetourOrig[i], 5); g_sndDetour[i] = nullptr; }
    for (int i = 0; i < 2; i++) {
        if (!g_sndVt[i]) continue;
        SndSetSlot(g_sndVt[i], 5, g_sndOrig[i][0]);
        SndSetSlot(g_sndVt[i], 7, g_sndOrig[i][1]);
        g_sndVt[i] = nullptr;
    }
    if (g_sndUpdateCall) {
        int rel = static_cast<int>(reinterpret_cast<char*>(g_sndUpdateOrig) - (g_sndUpdateCall + 5));
        HudWrite(g_sndUpdateCall + 1, reinterpret_cast<const unsigned char*>(&rel), 4);
        g_sndUpdateCall = nullptr;
    }
}

// ---- the cheat commands the mod needs, with sv_cheats off ----
// The mod turns the bodies with setang, moves portals with portal_place and change_portalgun_linkage_id and hands the
// gun over with give. Each checks sv_cheats in its own handler. But while sv_cheats is on the game turns off Steam
// achievements for the session ("Stats and achievements are disabled: cheats turned on in this app session"), and
// the player could noclip. So sv_cheats stays 0 and the scripts send "cmd1|cmd2 solo_do <key> <command> <args>":
// the plugin checks the key (made at load, handed to the scripts at ServerActivate: solo/main.nut SoloCheatCmd),
// points server.dll's command client at the sender and calls the command's handler with sv_cheats reading 1 for
// just that call. Nothing else sees the value: no change callback runs, the matchmaking session keeps sv_cheats 0.
// The player's own "setang" or "noclip" in the console still meets sv_cheats 0.
// Layout (server.dll ConCommand constructor): +0x0C name, +0x14 flags, +0x18 handler (void(const CCommand&)),
// +0x20 bit 1 = that handler type. ConVar: +0x0C name, +0x1C parent, +0x30 int value.
struct ModCmd { const char* name; char* obj; };
static ModCmd g_modCmds[] = { { "setang", nullptr }, { "portal_place", nullptr }, { "change_portalgun_linkage_id", nullptr }, { "give", nullptr } };
static char g_cmdKey[20];
static int* g_svCheatsValue = nullptr;          // sv_cheats' int value (its parent ConVar's)
static int* g_cmdClientVar = nullptr;           // server.dll's command client (slot: entity index - 1)
static bool g_modCmdsLooked = false, g_modCmdsOk = false;

static bool InModule(HMODULE mod, const void* p, bool code) {
    char* base = reinterpret_cast<char*>(mod);
    IMAGE_NT_HEADERS* nt = reinterpret_cast<IMAGE_NT_HEADERS*>(base + reinterpret_cast<IMAGE_DOS_HEADER*>(base)->e_lfanew);
    IMAGE_SECTION_HEADER* s = IMAGE_FIRST_SECTION(nt);
    for (int i = 0; i < nt->FileHeader.NumberOfSections; i++, s++) {
        if (code && !(s->Characteristics & IMAGE_SCN_MEM_EXECUTE)) continue;
        const char* a = base + s->VirtualAddress;
        if (p >= a && p < a + s->Misc.VirtualSize) return true;
    }
    return false;
}
// first occurrence of `bytes` in the module's code (or, code false, its other readable sections)
static char* ModFind(HMODULE mod, const unsigned char* bytes, size_t n, bool code) {
    char* base = reinterpret_cast<char*>(mod);
    IMAGE_NT_HEADERS* nt = reinterpret_cast<IMAGE_NT_HEADERS*>(base + reinterpret_cast<IMAGE_DOS_HEADER*>(base)->e_lfanew);
    IMAGE_SECTION_HEADER* s = IMAGE_FIRST_SECTION(nt);
    for (int i = 0; i < nt->FileHeader.NumberOfSections; i++, s++) {
        const bool isCode = (s->Characteristics & IMAGE_SCN_MEM_EXECUTE) != 0;
        if (isCode != code || !(s->Characteristics & IMAGE_SCN_MEM_READ) || s->Misc.VirtualSize < n) continue;
        unsigned char* p = reinterpret_cast<unsigned char*>(base + s->VirtualAddress);
        unsigned char* last = p + s->Misc.VirtualSize - n;
        for (unsigned char* q = p; q <= last;) {
            unsigned char* hit = static_cast<unsigned char*>(memchr(q, bytes[0], static_cast<size_t>(last - q) + 1));
            if (!hit) break;
            if (memcmp(hit, bytes, n) == 0) return reinterpret_cast<char*>(hit);
            q = hit + 1;
        }
    }
    return nullptr;
}
// a server.dll console command's object, from its static constructor: push <name>; mov ecx, <object>
static char* FindConCommand(HMODULE sv, const char* name) {
    unsigned char str[80];
    const size_t len = strlen(name);
    if (len + 2 > sizeof(str)) return nullptr;
    str[0] = 0; memcpy(str + 1, name, len); str[len + 1] = 0;
    char* at = ModFind(sv, str, len + 2, false);
    if (!at) return nullptr;
    const char* nameVa = at + 1;
    unsigned char push[5] = { 0x68 };
    memcpy(push + 1, &nameVa, 4);
    char* base = reinterpret_cast<char*>(sv);
    IMAGE_NT_HEADERS* nt = reinterpret_cast<IMAGE_NT_HEADERS*>(base + reinterpret_cast<IMAGE_DOS_HEADER*>(base)->e_lfanew);
    IMAGE_SECTION_HEADER* s = IMAGE_FIRST_SECTION(nt);
    for (int i = 0; i < nt->FileHeader.NumberOfSections; i++, s++) {
        if (!(s->Characteristics & IMAGE_SCN_MEM_EXECUTE)) continue;
        unsigned char* p = reinterpret_cast<unsigned char*>(base + s->VirtualAddress);
        unsigned char* last = p + s->Misc.VirtualSize - 10;
        for (unsigned char* q = p; q <= last;) {
            unsigned char* hit = static_cast<unsigned char*>(memchr(q, 0x68, static_cast<size_t>(last - q) + 1));
            if (!hit) break;
            q = hit + 1;
            if (memcmp(hit, push, 5) != 0 || hit[5] != 0xB9) continue;
            char* obj = *reinterpret_cast<char**>(hit + 6);
            if (!InModule(sv, obj, false) || *reinterpret_cast<const char**>(obj + 0x0C) != nameVa) continue;
            void* fn = *reinterpret_cast<void**>(obj + 0x18);
            if (!(obj[0x20] & 2) || !InModule(sv, fn, true)) continue;
            return obj;
        }
    }
    return nullptr;
}
static void ModCmdsLook() {
    if (g_modCmdsLooked) return;
    HMODULE sv = GetModuleHandleA("server.dll");
    if (!sv) return;
    g_modCmdsLooked = true;
    __try {
        for (ModCmd& c : g_modCmds) {
            c.obj = FindConCommand(sv, c.name);
            if (!c.obj) { char m[96]; _snprintf_s(m, sizeof(m), _TRUNCATE, "cheat cmds: %s not found", c.name); Log(m); }
        }
        // setang's handler starts: push ebp; mov ebp, esp; mov eax, [sv_cheats]; ... call UTIL_GetCommandClient
        // (mov eax, [command client]; inc eax ...)
        char* setang = g_modCmds[0].obj;
        unsigned char* fn = setang ? *reinterpret_cast<unsigned char**>(setang + 0x18) : nullptr;
        if (fn && fn[0] == 0x55 && fn[1] == 0x8B && fn[2] == 0xEC && fn[3] == 0xA1) {
            char* cvar = **reinterpret_cast<char***>(fn + 4);
            char* parent = cvar ? *reinterpret_cast<char**>(cvar + 0x1C) : nullptr;
            const char* nm = parent ? *reinterpret_cast<const char**>(parent + 0x0C) : nullptr;
            if (nm && strcmp(nm, "sv_cheats") == 0) g_svCheatsValue = reinterpret_cast<int*>(parent + 0x30);
            for (int i = 4; i < 0x40 && fn; i++) {
                if (fn[i] != 0xE8) continue;
                unsigned char* get = reinterpret_cast<unsigned char*>(RelTarget(reinterpret_cast<char*>(fn + i + 1)));
                if (!InModule(sv, get, true) || get[0] != 0xA1 || get[5] != 0x40) continue;   // mov eax, [g]; inc eax
                int* var = *reinterpret_cast<int**>(get + 1);
                // the only writer: SetCommandClient(int) - mov eax, [ebp+8]; mov [g], eax
                unsigned char st[8] = { 0x8B, 0x45, 0x08, 0xA3 };
                memcpy(st + 4, &var, 4);
                if (ModFind(sv, st, sizeof(st), true)) g_cmdClientVar = var;
                break;
            }
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { Log("cheat cmds: lookup crashed"); }
    g_modCmdsOk = g_svCheatsValue && g_cmdClientVar;
    for (ModCmd& c : g_modCmds) if (!c.obj) g_modCmdsOk = false;
    Log(g_modCmdsOk ? "cheat cmds: the mod's commands run with sv_cheats off" : "cheat cmds: sv_cheats or the command client not found");
    // without them the swap and the portals break: keep the mod playable, with the game's own achievement block
    if (!g_modCmdsOk) ServerCommand("sv_cheats 1\n");
}
static void ModCmdKeyMake() {
    if (g_cmdKey[0]) return;
    LARGE_INTEGER now; QueryPerformanceCounter(&now);
    unsigned int x = static_cast<unsigned int>(now.QuadPart) ^ (GetCurrentProcessId() << 16) ^ GetTickCount();
    for (int i = 0; i < 16; i++) { x = x * 1103515245u + 12345u; g_cmdKey[i] = static_cast<char>('a' + (x >> 16) % 26); }
    g_cmdKey[16] = 0;
}
// the client slot (entity index - 1) of a client's edict: the plugin's own SetCommandClient is not called for every
// command (it stays -1), the edict is
static int EdictSlot(void* edict) {
    if (!edict || !g_edictBase || g_edictSize <= 0) return -1;
    const ptrdiff_t off = static_cast<char*>(edict) - g_edictBase;
    if (off <= 0 || off % g_edictSize) return -1;
    return static_cast<int>(off / g_edictSize) - 1;
}
// "solo_do <key> <command> <args...>" from client slot `slot` (0 = player 1)
static void ModCmdRun(const CCommand& args, int slot) {
    if (args.argc < 3 || strcmp(args.argv[1], g_cmdKey) != 0) { Log("cheat cmds: solo_do without the key refused"); return; }
    ModCmdsLook();
    ModCmd* c = nullptr;
    for (ModCmd& m : g_modCmds) if (_stricmp(m.name, args.argv[2]) == 0) c = &m;
    if (!c || !c->obj || !g_svCheatsValue || !g_cmdClientVar || slot < 0) {
        char m[120]; _snprintf_s(m, sizeof(m), _TRUNCATE, "cheat cmds: can't run %s", args.argv[2]); Log(m); return;
    }
    // the command as the game would have it: "<command> <args>"
    CCommand* sub = new CCommand;
    memset(sub, 0, sizeof(*sub));
    size_t at = 0;
    for (int i = 2; i < args.argc && sub->argc < 64; i++) {
        const size_t n = strlen(args.argv[i]);
        if (at + n + 1 > sizeof(sub->argvBuffer)) break;
        memcpy(sub->argvBuffer + at, args.argv[i], n + 1);
        sub->argv[sub->argc++] = sub->argvBuffer + at;
        at += n + 1;
    }
    size_t s = 0;
    for (int i = 0; i < sub->argc; i++) {
        const size_t n = strlen(sub->argv[i]);
        if (s + n + 2 > sizeof(sub->argSBuffer)) break;
        if (i) sub->argSBuffer[s++] = ' ';
        memcpy(sub->argSBuffer + s, sub->argv[i], n);
        s += n;
        if (i == 0) sub->argv0size = static_cast<int>(s + 1);
    }
    sub->argSBuffer[s] = 0;
    typedef void(__cdecl * Handler)(const CCommand&);
    Handler fn = *reinterpret_cast<Handler*>(c->obj + 0x18);
    const int oldCheats = *g_svCheatsValue, oldClient = *g_cmdClientVar;
    *g_cmdClientVar = slot;
    *g_svCheatsValue = 1;
    __try { fn(*sub); } __except (EXCEPTION_EXECUTE_HANDLER) { Log("cheat cmds: handler crashed"); }
    *g_svCheatsValue = oldCheats;
    *g_cmdClientVar = oldClient;
    delete sub;
}

// Options > Play Solo > achievements: tells the scripts (solo/achievements.nut SoloAchMode). The plugin leaves
// sv_cheats alone - 0 unless the player turns it on (the mod's own cheat commands go through solo_do either way);
// the achievements themselves are gated in AchCheckHook. Only when the solo_do lookup failed does the mod need
// sv_cheats 1 (ModCmdsLook).
static void AchCheatsApply() {
    if (!g_serverActive || !g_soloActive) return;
    ModCmdsLook();
    const bool on = SettingOn("achievements") && g_modCmdsOk;
    char line[120];
    _snprintf_s(line, sizeof(line), _TRUNCATE, "script if (\"SoloAchMode\" in getroottable()) SoloAchMode(%d, 0)\n", on ? 1 : 0);
    ServerCommand(line);
}

// The game's own gate for every stat and award write (matchmaking.dll, SIG_MmAchCheck) asks the match session's
// "game/sv_cheats". In this splitscreen play it said no for a whole game run in which sv_cheats was 0 from launch: the
// session's value does not follow the convar (or there is no session). So the plugin answers for achievements
// (entries named "ACH.", their progress included) itself: allowed only with Options > Play Solo > achievements on and
// sv_cheats 0 every frame since this map was loaded (a cheat turned on in a map spoils that map until the next load;
// solo_do's own moment of sv_cheats 1 happens inside a handler and is never seen here); refused otherwise, whatever the
// game's check says. The gestures ("MP.taunt.own/use.*", which the mod locks and hands out by its own progress:
// solo/gesture.nut) and the game's own co-op progress ("MP.complete.<map>") are always refused. Anything else
// (GI.lesson., CFG., ...) meets the game's own check. All of this only while solo play is on: the hook goes in when it
// starts and comes out when it ends (SoloActivate / SoloDeactivate), so single player and an ordinary co-op game write
// their achievements, gestures and co-op progress by the game's own rules.
static char* g_mmCheck = nullptr;
static unsigned char g_mmCheckOrig[9];
static unsigned char* g_mmCheckTramp = nullptr;
static bool g_mapCheated = false;   // sv_cheats was seen on since this map's load (GameFrame)
static bool g_mmAllowLogged = false;
// the check's own name lookup: kv->GetString("name", "") (thiscall), with its two string arguments
typedef const char*(__thiscall * MmGetStringFn)(void* kv, const char* key, const char* def);
static MmGetStringFn g_mmGetString = nullptr;
static const char* g_mmKeyName = nullptr;
static const char* g_mmKeyDef = nullptr;
static bool AchWritesAllowed() {
    return g_soloActive && SettingOn("achievements") && g_modCmdsOk && g_svCheatsValue && *g_svCheatsValue == 0 && !g_mapCheated;
}
static bool __stdcall AchCheckHook(void* kv) {
    typedef bool(__stdcall * Fn)(void*);
    // outside solo play the game's own check answers everything (SoloDeactivate also takes the hook out)
    if (!g_soloActive) return reinterpret_cast<Fn>(g_mmCheckTramp)(kv);
    const char* name = nullptr;
    if (g_mmGetString && kv) __try { name = g_mmGetString(kv, g_mmKeyName, g_mmKeyDef); } __except (EXCEPTION_EXECUTE_HANDLER) { name = nullptr; }
    if (name && strncmp(name, "ACH.", 4) == 0) {
        // achievements: only with the setting on and no cheat since the map load - off refuses them outright,
        // whatever the game's own check would say
        if (!AchWritesAllowed()) return false;
        if (!g_mmAllowLogged) { g_mmAllowLogged = true; Log("achievements: achievement writes allowed (sv_cheats 0 since the map load)"); }
        return true;
    }
    // the gestures (MP.taunt.*: the mod locks and hands them out by its own progress) and the game's own co-op progress
    // (MP.complete.*) are never written from this play, even if the game's check would let them through
    if (name && strncmp(name, "MP.", 3) == 0) return false;
    return reinterpret_cast<Fn>(g_mmCheckTramp)(kv);
}
static void PatchAchCheck() {
    if (g_mmCheck) return;
    char* fn = Sig(SIG_MmAchCheck);
    // push ebp; mov ebp, esp; mov ecx, [abs]: 9 bytes that run the same anywhere
    static const unsigned char kHead[5] = { 0x55, 0x8B, 0xEC, 0x8B, 0x0D };
    // ... mov ecx, [ebp+8]; push ebx; push esi; push <"">; push <"name">; xor bl, bl; call GetString
    static const unsigned char kName[6] = { 0x8B, 0x4D, 0x08, 0x53, 0x56, 0x68 };
    if (!fn || memcmp(fn, kHead, sizeof(kHead)) != 0 || memcmp(fn + 0x35, kName, sizeof(kName)) != 0 ||
        static_cast<unsigned char>(fn[0x3F]) != 0x68 || static_cast<unsigned char>(fn[0x46]) != 0xE8) {
        Log("achievements: the game's write check not found - its own rules stay");
        return;
    }
    g_mmKeyDef = *reinterpret_cast<const char**>(fn + 0x3B);
    g_mmKeyName = *reinterpret_cast<const char**>(fn + 0x40);
    g_mmGetString = reinterpret_cast<MmGetStringFn>(RelTarget(fn + 0x47));
    if (strcmp(g_mmKeyName, "name") != 0) { Log("achievements: the game's write check differs - its own rules stay"); return; }
    if (!g_mmCheckTramp) {
        g_mmCheckTramp = ExecAlloc(16);
        if (!g_mmCheckTramp) return;
    }
    memcpy(g_mmCheckOrig, fn, 9);
    ExecOpen(g_mmCheckTramp, 16);
    memcpy(g_mmCheckTramp, fn, 9);
    g_mmCheckTramp[9] = 0xE9;
    const int back = static_cast<int>((fn + 9) - reinterpret_cast<char*>(g_mmCheckTramp + 14));
    memcpy(g_mmCheckTramp + 10, &back, 4);
    ExecSeal(g_mmCheckTramp, 16);
    unsigned char jmp[5] = { 0xE9 };
    const int rel = static_cast<int>(reinterpret_cast<char*>(&AchCheckHook) - (fn + 5));
    memcpy(jmp + 1, &rel, 4);
    if (!HudWrite(fn, jmp, 5)) { Log("achievements: write check patch failed"); return; }
    g_mmCheck = fn;
    Log("achievements: the game's write check lets achievements through by sv_cheats since the map load");
}
static void UnpatchAchCheck() {
    if (!g_mmCheck) return;
    HudWrite(g_mmCheck, g_mmCheckOrig, 5);
    g_mmCheck = nullptr;
}

// ---- solo play on / off ----
// The mod is installed for the whole game, but only the game Play Solo started is solo play. Single player, the menu's
// own co-op games (online, hosting it or joining one, and the "local splitscreen" button's two-player game) and the main
// menu must run the game as it is. The game itself cannot tell Play Solo's game from the menu's local splitscreen one
// (both are a local splitscreen game with no match session - checked: a match session test let the menu's splitscreen
// game in), so the plugin remembers who started it (g_playSoloSession: the Play Solo button, or "+exec solo" on the
// command line). mapspawn.nut waits for the first player and IsLocalSplitScreen(), then sends "solo_session 1"; only in
// Play Solo's session it is solo play, and the scripts are told to load the mod (SoloGateGo). (The map's name alone
// cannot tell either: every co-op game loads the same mp_coop_* maps.) Every
// patch of the game's code that changes what a player sees or gets goes in here and comes out at the map's end
// (LevelShutdown), so nothing is left behind for whatever is played next - a friend's game too, which never loads a map
// of its own (no LevelInit there). The hooks that stay in for the whole run (sound, menu, bot input) look at g_soloActive.
// this map is a co-op map: an official mp_coop_* one (by name, LevelInit), or any map the server runs for two players
// (ServerActivate's clientMax, the engine's "maxplayers set to 2"): a Workshop map's name is "workshop\<file>\<name>"
static bool g_coopMap = false;
static std::string g_mapName;    // this map's name as the game has it (LevelInit): "mp_coop_doors", "workshop\<file>\<name>"

// ---- brush entity floor data for a map that ships without it (a Workshop map): solo/maps/<map>.nut comes from
// tools/brushfloors.py for the official maps; any other map gets the same data built from its BSP here (solo_floors.h)
// as solo/floorcache/<map, "\\" and "/" as "_">.nut, which entfloor.nut includes instead. Made each time solo play starts
// on such a map (well under 0.2 s), so a changed map or an update of the mod never leaves stale data behind.
static void FloorDataMake() {
    if (g_mapName.empty()) return;
    char root[kPathU8] = {0};
    HMODULE self = nullptr;
    GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
        reinterpret_cast<LPCSTR>(&FloorDataMake), &self);
    ModuleFileU8(self, root, sizeof(root));
    for (int up = 0; up < 3; up++) { char* s = strrchr(root, '\\'); if (s) *s = 0; }   // ...\update\addons\x.dll -> ...\Portal 2
    const std::string vs = std::string(root) + "\\update\\scripts\\vscripts\\solo\\";
    std::string shipped = vs + "maps\\" + g_mapName + ".nut";
    for (char& c : shipped) if (c == '/') c = '\\';
    if (FileExistsU8(shipped.c_str())) return;
    std::string flat = g_mapName;
    for (char& c : flat) if (c == '\\' || c == '/') c = '_';
    std::string text, why;
    const DWORD t0 = GetTickCount();
    if (!solo_floors::BuildMapNut(root, g_mapName, text, why)) { Log(("floors: no data for " + g_mapName + " (" + why + ")").c_str()); return; }
    CreateDirectoryW(PathW((vs + "floorcache").c_str()).c_str(), nullptr);
    const std::string path = vs + "floorcache\\" + flat + ".nut";
    HANDLE h = CreateFileW(PathW(path.c_str()).c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    DWORD wrote = 0;
    const bool ok = h != INVALID_HANDLE_VALUE && WriteFile(h, text.data(), (DWORD)text.size(), &wrote, nullptr) && wrote == text.size();
    if (h != INVALID_HANDLE_VALUE) CloseHandle(h);
    char m[300];
    _snprintf_s(m, sizeof(m), _TRUNCATE, "floors: %s data for %s built from its BSP (%u ms, %u bytes)%s%s", ok ? "brush floor" : "COULD NOT WRITE the",
        g_mapName.c_str(), (unsigned)(GetTickCount() - t0), (unsigned)text.size(), why.empty() ? "" : " -", why.c_str());
    Log(m);
}
static void SoloPushScriptState() {
    // the scripts' language: solo/chat.nut SoloL
    ServerCommand(g_langEn ? "script ::SoloLang <- \"en\"\n" : "script ::SoloLang <- \"ko\"\n");
    // the key of "solo_do" (ModCmdRun): the scripts' cheat commands
    char key[80];
    _snprintf_s(key, sizeof(key), _TRUNCATE, "script ::SoloCmdKey <- \"%s\"\n", g_cmdKey);
    ServerCommand(key);
    AchCheatsApply();
    SettingsPush();   // Options > Play Solo (solo/settings.nut)
}
// ---- name2 (the second splitscreen player's name, an archived client cvar) ----
// The scripts name the bot through name2 on every solo map (solo/chat.nut SoloChatSetName), so config.cfg kept the
// bot's name and the menu's own local splitscreen game showed it for player 2. The value it had before solo play is
// kept here and put back when solo play goes off.
// A cvar is read from the engine's command list: VEngineCvar007 (vstdlib.dll), the list head at +48 (CCvar's
// m_pConCommandList); a ConCommandBase's next at +0x04 and name at +0x0C; a ConVar's parent at +0x1C and its string
// at the parent's +0x24 (the int value at +0x30, as sv_cheats is read in ModCmdsLook).
static const char* CvarString(const char* name) {
    static char* cvar = nullptr;
    if (!cvar) {
        HMODULE vs = GetModuleHandleA("vstdlib.dll");
        CreateInterfaceFn ci = vs ? (CreateInterfaceFn)GetProcAddress(vs, "CreateInterface") : nullptr;
        cvar = ci ? static_cast<char*>(ci("VEngineCvar007", nullptr)) : nullptr;
        if (!cvar) return nullptr;
    }
    __try {
        char* p = *reinterpret_cast<char**>(cvar + 48);
        for (int n = 0; p && n < 20000; n++, p = *reinterpret_cast<char**>(p + 0x04)) {
            const char* nm = *reinterpret_cast<const char**>(p + 0x0C);
            if (!nm || _stricmp(nm, name) != 0) continue;
            char* parent = *reinterpret_cast<char**>(p + 0x1C);
            if (!parent) parent = p;
            return *reinterpret_cast<const char**>(parent + 0x24);
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {}
    return nullptr;
}
static std::string g_name2Before;   // name2 before solo play (empty: not read)
static bool Name2IsBot(const char* v) {
    // solo/chat.nut: SOLO_CHAT_NAME "동행 봇 " / SOLO_CHAT_NAME_EN, and the same with an "x" (sent first to force a change)
    static const char* bots[] = { "\xEB\x8F\x99\xED\x96\x89 \xEB\xB4\x87 ", "Companion Bot" };
    for (const char* b : bots) {
        const size_t n = strlen(b);
        if (strncmp(v, b, n) == 0 && (v[n] == 0 || (v[n] == 'x' && v[n + 1] == 0))) return true;
    }
    return false;
}
static void Name2Keep() {
    const char* v = CvarString("name2");
    if (!v) { Log("name2: not found in the cvar list"); return; }
    if (Name2IsBot(v) || strchr(v, '"')) return;
    g_name2Before = v;
}
static void Name2Restore() {
    if (g_name2Before.empty()) return;
    const char* v = CvarString("name2");
    if (v && strcmp(v, g_name2Before.c_str()) == 0) return;
    std::string cmd = "name2 \"" + g_name2Before + "\"\n";
    ServerCommand(cmd.c_str());
}

static void SoloActivate() {
    if (g_soloActive) return;
    if (!g_coopMap || !g_serverActive) { Log("solo: solo_session outside a running co-op map - ignored"); return; }
    if (!g_playSoloSession) { Log("solo: this game was not started by Play Solo (the menu's own co-op game) - the mod stays off"); return; }
    g_soloActive = true;
    Log("solo: solo play on (Play Solo's local splitscreen game on a co-op map)");
    Name2Keep();
    SigResolveAll(); ModCmdsLook(); PatchPauseMenuRes(); PatchRateMap(); PatchAchCheck(); PatchViewReset(); PatchFunnelMenu(); PatchCatapultMenu();
    PatchWaitWheel(); PatchProgressSignDay(); NameMsgPatch(); RadialFileSolo(true); LangSolo(true);
    FloorDataMake();   // (before the scripts load: entfloor.nut includes it)
    // the scripts load the mod now (mapspawn.nut), then get its state - in this order, the command buffer runs them so
    ServerCommand("script if (\"SoloGateGo\" in getroottable()) SoloGateGo()\n");
    SoloPushScriptState();
}
// every solo patch out (each one does nothing when it is not in); unloading: the radial file's path only (no reload)
static void SoloDeactivate(bool unloading = false) {
    const bool was = g_soloActive;
    g_soloActive = false;
    UnpatchAchCheck(); UnpatchRateMap(); UnpatchPauseMenuRes(); UnpatchViewReset(); UnpatchFunnelMenu(); UnpatchCatapultMenu(); UnpatchWaitWheel();
    UnpatchProgressSignDay(); NameMsgUnpatch(); HudUnpatch(); RadialFileSolo(false, !unloading);
    if (!unloading) LangSolo(false);
    g_hudShow = 0; g_stackOn = false; g_catapultTargets.clear(); g_clipFloors.clear();
    // the stack box's state goes with the map: a map left with the box up (a run over with its actions kept) would
    // otherwise keep the next map's wait wedge a countdown while the scripts there have no stack (report 42)
    g_stackStacking = false; g_stackTall = false; g_wheelHint = false; g_stackWaitPicked = 3; g_following = false;
    if (was && !unloading) Name2Restore();
    if (was) Log("solo: solo play off - the game's own code back");
}

class SoloRadialPlugin {
public:
    // 0
    virtual bool Load(CreateInterfaceFn interfaceFactory, CreateInterfaceFn gameServerFactory) {
        if (m_loaded) return false;   // already loaded at startup (addons/solo_radial.vdf): a second plugin_load is refused
        HMODULE t0 = GetModuleHandleA("tier0.dll");
        if (t0) {
            g_Msg = (MsgFn)GetProcAddress(t0, "Msg");
            auto memAlloc = reinterpret_cast<void**>(GetProcAddress(t0, "g_pMemAlloc"));
            g_memAlloc = memAlloc ? *memAlloc : nullptr;
        }
        g_engine = interfaceFactory ? interfaceFactory("VEngineServer022", nullptr) : nullptr;
        g_enginetrace = interfaceFactory ? interfaceFactory("EngineTraceServer004", nullptr) : nullptr;
        g_modelInfo = interfaceFactory ? interfaceFactory("VModelInfoServer002", nullptr) : nullptr;
        g_enginevgui = interfaceFactory ? interfaceFactory("VEngineVGui001", nullptr) : nullptr;
        Log(g_engine ? "loaded (engine ok)" : "loaded but VEngineServer022 missing!");
        // the mod's key commands (aliases) in every game, so a key the mod bound never comes up "Unknown command"
        ServerCommand("exec solo_binds\n");
        if (g_engine) { SoloSaveDirMake(); SoloLogRotate(); SettingsLoad(); HookMenu(); KeysDefaultsHook(); LoadLocalization(); HookBotInput(); HookSound(); ModCmdKeyMake(); m_loaded = true; }
        // a launch straight into Play Solo's game (tools/launch.ps1: "+exec solo ... +ss_map <map>"): the first map load is
        // its start ("+exec solo" itself, not solo_binds or the like)
        if (const char* cl = GetCommandLineA()) {
            for (const char* p = strstr(cl, "+exec solo"); p; p = strstr(p + 1, "+exec solo")) {
                const char after = p[10];
                if (after == 0 || after == ' ' || after == '\t' || after == '"' || after == '.') { PlaySoloMark(0); Log("solo: launched with +exec solo - the first map is Play Solo's"); break; }
            }
        }
        return g_engine != nullptr;
    }
    virtual void Unload() { ReportUploadStop(); ReportImeUnhook(); SoloDeactivate(true); UnpatchKbmTitle(); UnhookSound(); UnhookBotInput(); UnhookMenu(); m_loaded = false; Log("unloaded"); } // 1
    virtual void Pause() {}                                                        // 2
    virtual void UnPause() {}                                                      // 3
    virtual const char* GetPluginDescription() { return "solo_radial (Portal 2 solo co-op)"; } // 4
    virtual void LevelInit(const char* map) {                                      // 5
        g_hudShow = 0; g_stackOn = false; g_counterOn = true;
        g_mapCheated = false; g_mmAllowLogged = false;
        // solo play is off until the scripts say this is a local splitscreen game (solo_session: SoloActivate); the map's
        // end already took everything out, this is for a level that was loaded without one
        SoloDeactivate();
        g_coopMap = map && _strnicmp(map, "mp_coop_", 8) == 0;
        g_mapName = map ? map : "";
        // a new game (the local client not connected - a changelevel keeps it) ends Play Solo's; the load Play Solo asked
        // for starts it again (a mark left by a button press that never loaded a map runs out)
        const int connected = EngineClientConnected();
        if (g_playSoloClientLeft) {
            char m[96];
            _snprintf_s(m, sizeof(m), _TRUNCATE, "solo: a client left before this load (local client connected: %d)", connected);
            Log(m);
        }
        const bool leftUnknown = g_playSoloClientLeft && connected < 0;
        g_playSoloClientLeft = false;
        if ((connected == 0 || leftUnknown) && g_playSoloSession) {
            g_playSoloSession = false;
            Log("solo: a new game - Play Solo's game is over");
            // solo.cfg's console settings back to the game's defaults for a game that is not Play Solo's (Play Solo
            // starting again just ran solo.cfg: leave them)
            if (!g_playSoloPending) {
                ServerCommand("ss_force_primary_fullscreen 0; ss_pipsplit 1; in_forceuser 0; sv_quota_stringcmdspersecond 40\n");
                Log("solo: solo.cfg's splitscreen and command quota settings back to the game's defaults");
            }
        }
        if (connected < 0) { static bool logged = false; if (!logged) { logged = true; Log("solo: engine IsConnected not as expected - Play Solo's game ends only with a client leaving"); } }
        if (g_playSoloPending) {
            g_playSoloPending = false;
            if (g_playSoloPendingAt == 0 || GetTickCount() - g_playSoloPendingAt < 180000) {
                g_playSoloSession = true;
                Log("solo: Play Solo's game starts");
            }
        }
    }
    virtual void ServerActivate(void*, int, int clientMax) {                       // 6
        // (the scripts' language, solo_do key and settings go to them once they say this is solo play: SoloActivate)
        g_serverActive = true;
        if (!g_coopMap && clientMax >= 2) {
            g_coopMap = true;
            Log("solo: a two-player map without an mp_coop_ name (a Workshop co-op map)");
        }
    }
    virtual void GameFrame(bool simulating) { if (g_svCheatsValue && *g_svCheatsValue) g_mapCheated = true; PerfFrame(); ReportFrame(); ReportDialogFrame(); ReportCloseFrame(); ReportNoticeFrame(); RateFallbackFrame(); ClientInFrame(); AfterFrame(); EdgeRefreshFrame(); BadgeFrame(); HoldFrame(); StackKeysFrame(); MpStatsFrame(); if (simulating) { ++g_serverTicks; solo_path::PathFrame(); } }   // 7
    virtual void LevelShutdown() { g_radialMenu = nullptr; g_radialPanel = 0; g_stackPanel = 0; g_edgeRefreshN = 0; MpStatsShutdown(); if (g_resetPending) SoloResetFiles(); SoloDeactivate(); g_coopMap = false; g_serverActive = false; g_nowHeld = false; g_holdOn = false; g_botInputEnt = 0; g_hudShow = 0; g_stackOn = false; g_catapultTargets.clear(); solo_path::g_path.Reset(); }      // 8
    virtual void ClientActive(void*) {}                                            // 9
    virtual void ClientFullyConnect(void*) {}                                      // 10
    virtual void ClientDisconnect(void*) {                                         // 11
        // Not the end of Play Solo's game by itself: restart_level reloads the map with a changelevel that calls this for
        // the players, and the game goes on (it ended the session there: the reloaded map came up as plain splitscreen).
        // The next LevelInit decides - the local client still connected is the same game. Only noted for when the
        // engine's connected test cannot be read (EngineClientConnected < 0).
        if (g_playSoloSession) g_playSoloClientLeft = true;
    }
    virtual void ClientPutInServer(void*, const char*) {}                          // 12
    virtual void SetCommandClient(int index) { g_cmdClient = index; }              // 13
    virtual void ClientSettingsChanged(void*) {}                                   // 14
    virtual PLUGIN_RESULT ClientConnect(bool*, void*, const char*, const char*, char*, int) { return PLUGIN_CONTINUE; } // 15
    virtual PLUGIN_RESULT ClientCommand(void* edict, const CCommand& args) {      // 16
        if (args.argc <= 0 || !args.argv[0]) return PLUGIN_CONTINUE;
        // the mod's own commands are for Play Solo's game alone (a local splitscreen game: every client is on this PC).
        // Anywhere else - an online co-op game this PC hosts above all, where the friend's client can send any command -
        // they are swallowed: none of them may run the host's console (solo_after), send its log out (solo_report_ui) or
        // touch the bot's state. solo_session itself only asks (SoloActivate wants a game Play Solo started).
        if (_strnicmp(args.argv[0], "solo_", 5) == 0 && _stricmp(args.argv[0], "solo_session") != 0 && !g_soloActive)
            return PLUGIN_STOP;
        LearnEdicts(edict);
        if (solo_path::HandlePathCommand(args)) return PLUGIN_STOP;
        if (_stricmp(args.argv[0], "solo_do") == 0) { ModCmdRun(args, EdictSlot(edict)); return PLUGIN_STOP; }
        // mapspawn.nut: a local splitscreen game - solo play if no match session is up (SoloActivate), the mod loads then
        if (_stricmp(args.argv[0], "solo_session") == 0) {
            if (args.argc >= 2 && atoi(args.argv[1]) != 0) SoloActivate();
            return PLUGIN_STOP;
        }
        // main.nut: the mod's build number (solo/build.nut) - the F8 report's version (solo_report_upload.h)
        if (_stricmp(args.argv[0], "solo_build") == 0) {
            if (args.argc >= 2) {
                const int b = atoi(args.argv[1]);
                if (b != g_soloBuild) { char m[64]; _snprintf_s(m, sizeof(m), _TRUNCATE, "build: %d", b); Log(m); }
                g_soloBuild = b;
            }
            return PLUGIN_STOP;
        }
        // the hub scoreboard totals (MpStatsFrame): on for this map; the client's own (older) numbers are dropped
        if (_stricmp(args.argv[0], "solo_mpstats_on") == 0) {
            if (!g_mpStatsOn) { MpStatsLoad(); g_mpStatsOn = true; g_mpStatsObj = nullptr; Log("mpstats: on"); }
            return PLUGIN_STOP;
        }
        if (_stricmp(args.argv[0], "mp_stats_data") == 0 && g_mpStatsOn) { Log("mpstats: client's mp_stats_data dropped"); return PLUGIN_STOP; }
        // the now key (+solo_now: cfg/solo_binds.cfg sends "cmd1 solo_now 1/0"): it comes down the same way as the
        // ping's signify, in the order the human did them, so each signify knows if the key was held when it was sent
        if (_stricmp(args.argv[0], "solo_now") == 0 && args.argc >= 2) {
            g_nowHeld = atoi(args.argv[1]) != 0;
            NowKeyPush();
            return PLUGIN_STOP;
        }
        // the now ping key (+solo_nowmenu: "cmd1 solo_nowmenu 1/0" around the game's +mouse_menu / -mouse_menu)
        if (_stricmp(args.argv[0], "solo_nowmenu") == 0 && args.argc >= 2) {
            g_nowMenu = atoi(args.argv[1]) != 0;
            g_nowMenuUpAt = g_nowMenu ? 0 : GetTickCount64();
            NowKeyPush();
            return PLUGIN_STOP;
        }
        // the mod's keys (cfg/solo_binds.cfg: "cmd1 solo_key <name>"): the script's command, in solo play only (above)
        if (_stricmp(args.argv[0], "solo_key") == 0 && args.argc >= 2) {
            static const char* const kKeys[][2] = {
                { "stop", "SoloCmd_Stop" }, { "stop_down", "SoloStopDown" }, { "stop_up", "SoloStopUp" },
                { "swap", "SoloCmd_Swap" }, { "report", "SoloCmd_Report" }, { "stack", "SoloCmd_Stack" },
                { "stack_clear", "SoloCmd_StackClear" }, { "peek_on", "SoloPeekOn" }, { "peek_off", "SoloPeekOff" },
            };
            for (const auto& k : kKeys) {
                if (_stricmp(args.argv[1], k[0]) != 0) continue;
                char line[160];
                _snprintf_s(line, sizeof(line), _TRUNCATE, "script if (\"%s\" in getroottable()) %s()\n", k[1], k[1]);
                ServerCommand(line);
                break;
            }
            return PLUGIN_STOP;
        }
        // a faith plate: origin, forward / left / up, entity index (solo/bot.nut SoloHookCatapults)
        if (_stricmp(args.argv[0], "solo_radial_catapult") == 0 && (args.argc == 13 || args.argc == 14)) {
            if (g_soloActive && g_catapultMenuSite) {
                CatapultTarget plate;
                for (int i = 0; i < 3; ++i) plate.origin[i] = static_cast<float>(atof(args.argv[1 + i]));
                for (int axis = 0; axis < 3; ++axis)
                    for (int i = 0; i < 3; ++i) plate.axes[axis][i] = static_cast<float>(atof(args.argv[4 + axis * 3 + i]));
                // the floor panel around the plate (every coop faith plate's: 96 / 64 out from the origin, flush with it,
                // its sides 8 down) - 4 more each way so a ping on a side counts too: the native trace stops just short of
                // the face it hits, which put the ping's end just outside a box that ended on the face
                const float mins[] = { -100, -68, -12 }, maxs[] = { 100, 68, 8 };
                memcpy(plate.mins, mins, sizeof(mins));
                memcpy(plate.maxs, maxs, sizeof(maxs));
                plate.lever = false;
                plate.hazard = false;
                plate.ent = args.argc == 14 ? atoi(args.argv[13]) : 0;
                g_catapultTargets.push_back(plate);
            }
            return PLUGIN_STOP;
        }
        // a lever's box: origin, forward / left / up, local mins, maxs, the lever model's entity index (outlined like a
        // button or a faith plate; solo/use.nut SoloSendLeverTargets)
        if (_stricmp(args.argv[0], "solo_radial_lever") == 0 && (args.argc == 19 || args.argc == 20)) {
            if (g_soloActive && g_catapultMenuSite) {
                CatapultTarget lever;
                for (int i = 0; i < 3; ++i) lever.origin[i] = static_cast<float>(atof(args.argv[1 + i]));
                for (int axis = 0; axis < 3; ++axis)
                    for (int i = 0; i < 3; ++i) lever.axes[axis][i] = static_cast<float>(atof(args.argv[4 + axis * 3 + i]));
                for (int i = 0; i < 3; ++i) {
                    lever.mins[i] = static_cast<float>(atof(args.argv[13 + i]));
                    lever.maxs[i] = static_cast<float>(atof(args.argv[16 + i]));
                }
                lever.lever = true;
                lever.hazard = false;
                lever.ent = args.argc == 20 ? atoi(args.argv[19]) : 0;
                g_catapultTargets.push_back(lever);
            }
            return PLUGIN_STOP;
        }
        // player 1's client sends to the server now (solo/bot.nut SoloHookCatapults): the script may send its many
        // ping menu commands (SoloClientIn)
        // (ClientInFrame answers once the client is fully in: the command itself arrives during the client's sign-on)
        if (_stricmp(args.argv[0], "solo_client_in") == 0) {
            if (g_soloActive) { g_clientInPending = true; g_clientInFullAt = 0; g_clientInAskedAt = GetTickCount(); }
            return PLUGIN_STOP;
        }
        // goo / a deadly pit: a trigger_hurt's world box, mins and maxs (solo/bot.nut SoloSendHazardTargets)
        if (_stricmp(args.argv[0], "solo_radial_hazard") == 0 && args.argc == 7) {
            if (g_soloActive && g_catapultMenuSite) {
                CatapultTarget box = {};
                for (int i = 0; i < 3; ++i) {
                    box.mins[i] = static_cast<float>(atof(args.argv[1 + i]));
                    box.maxs[i] = static_cast<float>(atof(args.argv[4 + i]));
                    box.axes[i][i] = 1.0f;
                }
                box.hazard = true;
                g_catapultTargets.push_back(box);
            }
            return PLUGIN_STOP;
        }
        // a world player clip a body stands on: its top's x/y box and height (solo/bot.nut SoloSendHazardTargets)
        if (_stricmp(args.argv[0], "solo_radial_clipfloor") == 0 && args.argc == 6) {
            if (g_soloActive) {
                ClipFloorBox b = {};
                b.lo[0] = static_cast<float>(atof(args.argv[1])); b.lo[1] = static_cast<float>(atof(args.argv[2]));
                b.hi[0] = static_cast<float>(atof(args.argv[3])); b.hi[1] = static_cast<float>(atof(args.argv[4]));
                b.z = static_cast<float>(atof(args.argv[5]));
                g_clipFloors.push_back(b);
            }
            return PLUGIN_STOP;
        }
        if (_stricmp(args.argv[0], "solo_setfirer") == 0 && args.argc >= 4) {
            int p = atoi(args.argv[1]), nw = atoi(args.argv[2]), od = atoi(args.argv[3]);
            bool ok = SetFirer(p, nw, od);
            char line[128];
            _snprintf_s(line, sizeof(line), _TRUNCATE, "script if (\"SoloSetFirerDone\" in getroottable()) SoloSetFirerDone(%d, %d)\n", p, ok ? 1 : 0);
            ServerCommand(line);
            return PLUGIN_STOP;
        }
        if (_stricmp(args.argv[0], "solo_handover") == 0 && (args.argc == 5 || args.argc == 8)) {
            int req = atoi(args.argv[1]);
            bool ok = Handover(args);
            char line[128];
            _snprintf_s(line, sizeof(line), _TRUNCATE, "script if (\"SoloHandoverDone\" in getroottable()) SoloHandoverDone(%d, %d)\n", req, ok ? 1 : 0);
            ServerCommand(line);
            return PLUGIN_STOP;
        }
        // solo_portaledge <portal> 2 <firer ent>: rebuild its edge once the client has that firer (the script sends it
        // for a portal and its partner after setfirer: a partner opening recolours the edge of the one already open)
        if (_stricmp(args.argv[0], "solo_portaledge") == 0 && args.argc >= 4 && atoi(args.argv[2]) == 2) {
            int idx = atoi(args.argv[1]), firer = atoi(args.argv[3]);
            if (idx > 0 && idx < 2048 && (firer == 1 || firer == 2)) QueueEdgeRefresh(idx, firer);
            return PLUGIN_STOP;
        }
        if (_stricmp(args.argv[0], "solo_clientportal") == 0 && args.argc >= 2) {   // debug: the client's copy of a portal
            int idx = atoi(args.argv[1]);
            if (idx <= 0 || idx >= 2048) return PLUGIN_STOP;
            HMODULE cl = GetModuleHandleA("client.dll");
            CreateInterfaceFn ci = cl ? (CreateInterfaceFn)GetProcAddress(cl, "CreateInterface") : nullptr;
            void* list = ci ? ci("VClientEntityList003", nullptr) : nullptr;
            char m[160] = "clientportal: no entity list";
            if (list) __try {
                typedef void*(__thiscall * GetEnt)(void*, int);
                void* e = (*reinterpret_cast<GetEnt**>(list))[3](list, idx);
                if (!e) _snprintf_s(m, sizeof(m), _TRUNCATE, "clientportal %d: none", idx);
                else {
                    char* c = reinterpret_cast<char*>(e);
                    _snprintf_s(m, sizeof(m), _TRUNCATE, "clientportal %d: firer 0x%X team %d glow 0x%X", idx,
                        *reinterpret_cast<unsigned int*>(c + 0x351c), *reinterpret_cast<int*>(c + 0xec), *reinterpret_cast<unsigned int*>(c + 0x350c));
                }
            } __except (EXCEPTION_EXECUTE_HANDLER) { _snprintf_s(m, sizeof(m), _TRUNCATE, "clientportal %d: fault", idx); }
            Log(m);
            return PLUGIN_STOP;
        }
        const bool wallGel = _stricmp(args.argv[0], "solo_wall_gel_probe") == 0;
        const int gelStride = wallGel ? 4 : 3;
        if ((wallGel || _stricmp(args.argv[0], "solo_gel_probe") == 0) &&
            args.argc >= 2 + gelStride && args.argc <= 2 + 12 * gelStride && (args.argc - 2) % gelStride == 0) {
            unsigned int mask = ProbeGel(args, (args.argc - 2) / gelStride, wallGel);
            char line[128];
            _snprintf_s(line, sizeof(line), _TRUNCATE, "script if (\"SoloGelProbeDone\" in getroottable()) SoloGelProbeDone(%d, %u)\n",
                        atoi(args.argv[1]), mask);
            ServerCommand(line);
            return PLUGIN_STOP;
        }
        // solo_botdrive <ent> <forward> <side> <buttons> <pitch> <yaw> <ticks>   - sent every script tick while driving:
        // quiet (logs only when driving starts or stops). pitch 999 = leave the view angles alone; pitch 998 = forward/side
        // are a world-frame (x, y) wish, split along the usercmd's own view yaw. 0 ticks / all 0 = off.
        if (_stricmp(args.argv[0], "solo_botdrive") == 0 && args.argc >= 8) {
            int ent = atoi(args.argv[1]);
            float fwd = (float)atof(args.argv[2]), side = (float)atof(args.argv[3]);
            int buttons = atoi(args.argv[4]) & (2 | 4);
            float pitch = (float)atof(args.argv[5]), yaw = (float)atof(args.argv[6]);
            int ticks = atoi(args.argv[7]);
            bool on = ticks > 0 && (fwd != 0 || side != 0 || buttons != 0 || pitch < 900.0f) && g_setupMoveCall;
            bool was = g_botInputEnt != 0;
            g_botInputFwd = fwd; g_botInputSide = side; g_botInputButtons = buttons;
            g_botInputAngOn = pitch < 900.0f; g_botInputPitch = pitch; g_botInputYaw = yaw;
            g_botInputWorld = pitch > 997.5f && pitch < 998.5f;
            g_botInputUntil = g_serverTicks + (unsigned)(ticks > 0 ? ticks : 0);
            g_botInputEnt = on ? ent : 0;
            if (on != was) {
                if (on) g_botInputHits = 0;
                Log(on ? (g_setupMoveCall ? "bot drive: on" : "bot drive: no hook!") : "bot drive: off");
            }
            return PLUGIN_STOP;
        }
        if (_stricmp(args.argv[0], "solo_laser_probe") == 0 && args.argc >= 2) {
            ProbeLasers(args);
            return PLUGIN_STOP;
        }
        if (_stricmp(args.argv[0], "solo_shottrace") == 0 && args.argc >= 8) {
            float a[3] = { (float)atof(args.argv[2]), (float)atof(args.argv[3]), (float)atof(args.argv[4]) };
            float b[3] = { (float)atof(args.argv[5]), (float)atof(args.argv[6]), (float)atof(args.argv[7]) };
            char res[256], line[384];
            // mask 0 (or none): the portal-shot mask. An id comes back as it was sent (the scripts' SoloShotAsk)
            unsigned int mask = args.argc >= 9 ? (unsigned int)strtoul(args.argv[8], nullptr, 0) : 0;
            const bool portalShot = mask == 0;
            if (portalShot) mask = SOLO_MASK_SHOT_PORTAL;
            char id[24] = "";
            if (args.argc >= 10) _snprintf_s(id, sizeof(id), _TRUNCATE, ", %d", atoi(args.argv[9]));
            bool ok = ShotTrace(atoi(args.argv[1]), a, b, mask, portalShot, res, sizeof(res));
            if (ok) _snprintf_s(line, sizeof(line), _TRUNCATE, "script if (\"SoloShotTraceDone\" in getroottable()) SoloShotTraceDone(1, %s%s)\n", res, id);
            else _snprintf_s(line, sizeof(line), _TRUNCATE, "script if (\"SoloShotTraceDone\" in getroottable()) SoloShotTraceDone(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, \"\"%s)\n", id);
            ServerCommand(line);
            return PLUGIN_STOP;
        }
        if (_stricmp(args.argv[0], "solo_holefind") == 0 && args.argc >= 14) {
            int botIdx = atoi(args.argv[1]);
            float eye[3] = { (float)atof(args.argv[2]), (float)atof(args.argv[3]), (float)atof(args.argv[4]) };
            float pos[3] = { (float)atof(args.argv[5]), (float)atof(args.argv[6]), (float)atof(args.argv[7]) };
            float hit[3] = { (float)atof(args.argv[8]), (float)atof(args.argv[9]), (float)atof(args.argv[10]) };
            float n[3] = { (float)atof(args.argv[11]), (float)atof(args.argv[12]), (float)atof(args.argv[13]) };
            float best[3] = {}, outN[3] = {}, outC[3] = {};
            int cells = 0;
            bool ok = HoleFind(botIdx, eye, pos, hit, n, best, outN, &cells, outC);
            int canShoot = 0;
            float aim[3] = {};
            if (ok && args.argc >= 21) {
                float botEye[3] = { (float)atof(args.argv[14]), (float)atof(args.argv[15]), (float)atof(args.argv[16]) };
                float pingN[3] = { (float)atof(args.argv[17]), (float)atof(args.argv[18]), (float)atof(args.argv[19]) };
                float slack = (float)atof(args.argv[20]);
                if (ThroughAimCalc(pos, pingN, botEye, best, slack, aim)) {
                    if (ShotLands(botIdx, botEye, aim, pingN)) canShoot = 1;
                }
            }
            char line[448];
            if (ok) {
                _snprintf_s(line, sizeof(line), _TRUNCATE,
                    "script if (\"SoloHoleFindDone\" in getroottable()) SoloHoleFindDone(1, %.1f, %.1f, %.1f, %.3f, %.3f, %.3f, %d, %.1f, %.1f, %.1f, %d, %.1f, %.1f, %.1f)\n",
                    best[0], best[1], best[2], outN[0], outN[1], outN[2], cells, outC[0], outC[1], outC[2], canShoot, aim[0], aim[1], aim[2]);
            } else {
                _snprintf_s(line, sizeof(line), _TRUNCATE,
                    "script if (\"SoloHoleFindDone\" in getroottable()) SoloHoleFindDone(0, 0, 0, 0, %.3f, %.3f, %.3f, 0, %.1f, %.1f, %.1f, 0, 0, 0, 0)\n",
                    outN[0], outN[1], outN[2], outC[0], outC[1], outC[2]);
            }
            ServerCommand(line);
            return PLUGIN_STOP;
        }
        // solo_fizzlers clear <walk 0|1> | add <mins xyz> <maxs xyz>: the fizzlers on now, for the spot search
        if (_stricmp(args.argv[0], "solo_fizzlers") == 0 && args.argc >= 2) {
            if (_stricmp(args.argv[1], "clear") == 0) {
                g_fizzlers.clear();
                g_fizzWalk = args.argc >= 3 && atoi(args.argv[2]) != 0;
            } else if (_stricmp(args.argv[1], "add") == 0 && args.argc >= 8) {
                FizzBox bx = {};
                for (int k = 0; k < 3; k++) {
                    bx.mins[k] = (float)atof(args.argv[2 + k]);
                    bx.maxs[k] = (float)atof(args.argv[5 + k]);
                }
                g_fizzlers.push_back(bx);
            }
            return PLUGIN_STOP;
        }
        if (_stricmp(args.argv[0], "solo_firespots") == 0 && args.argc >= 18) {
            HandleFireSpotsCmd(args);
            return PLUGIN_STOP;
        }
        if (_stricmp(args.argv[0], "solo_heldskip") == 0 && args.argc >= 2) {
            g_heldSkipIdx = atoi(args.argv[1]);
            return PLUGIN_STOP;
        }
        if (_stricmp(args.argv[0], "solo_follow") == 0 && args.argc >= 2) {
            g_following = atoi(args.argv[1]) != 0;
            return PLUGIN_STOP;
        }
        if (_stricmp(args.argv[0], "solo_bothands") == 0 && args.argc >= 2) {
            g_botHands = atoi(args.argv[1]);
            return PLUGIN_STOP;
        }
        if (_stricmp(args.argv[0], "solo_autoslot") == 0 && args.argc >= 2) {
            g_autoSlot = atoi(args.argv[1]) == 1 ? 1 : 0;
            return PLUGIN_STOP;
        }
        if (_stricmp(args.argv[0], "solo_hud") == 0 && args.argc >= 6) {
            if (!g_soloActive) return PLUGIN_STOP;   // (the challenge HUD is the game's own outside solo play)
            bool ok = HudSet(atoi(args.argv[1]), atoi(args.argv[2]), atoi(args.argv[3]), atoi(args.argv[4]), atoi(args.argv[5]));
            char line[128];
            _snprintf_s(line, sizeof(line), _TRUNCATE, "script if (\"SoloHudDone\" in getroottable()) SoloHudDone(%d)\n", ok ? 1 : 0);
            ServerCommand(line);
            return PLUGIN_STOP;
        }
        if (_stricmp(args.argv[0], "solo_stackhud") == 0) {
            if (!g_soloActive || !HudPatch() || args.argc < 2) return PLUGIN_STOP;
            g_stackOn = atoi(args.argv[1]) != 0;
            g_stackStacking = false;   // stacking: the box with its title (not while a stack runs)
            g_stackTall = false;
            for (int i = 2; i < args.argc; i++) {
                if (_stricmp(args.argv[i], "SkTitle=1") == 0 || _stricmp(args.argv[i], "SkUTitle=1") == 0) g_stackStacking = g_stackOn;
                if (_stricmp(args.argv[i], "SkUBg=1") == 0) g_stackTall = true;
            }
            g_wheelHint = false;       // the script's "Sk*=0" hid it
            // the element only draws while g_hudShow is on: with the box up it stays on, the counter by its own flag
            g_hudShow = (g_stackOn || g_counterOn) ? 1 : 0;
            bool ok = StackHud(args);
            if (g_stackOn) CounterVisible(g_counterOn);
            WaitHintAgain();
            char line[128];
            _snprintf_s(line, sizeof(line), _TRUNCATE, "script if (\"SoloStackHudDone\" in getroottable()) SoloStackHudDone(%d)\n", ok ? 1 : 0);
            ServerCommand(line);
            return PLUGIN_STOP;
        }
        if (_stricmp(args.argv[0], "solo_stackhold") == 0 && args.argc >= 2) { HoldSet(atoi(args.argv[1]) != 0); return PLUGIN_STOP; }
        if (_stricmp(args.argv[0], "solo_vguidump") == 0) {
            if (!IPanelOk()) { Log("vguidump: no IPanel"); return PLUGIN_STOP; }
            __try { DumpPanels(ClientRoot(), 0, args.argc > 1 ? atoi(args.argv[1]) : 3); } __except (EXCEPTION_EXECUTE_HANDLER) { Log("vguidump: fault"); }
            return PLUGIN_STOP;
        }
        if (_stricmp(args.argv[0], "solo_progress_get") == 0) { ProgressGet(); return PLUGIN_STOP; }
        if (_stricmp(args.argv[0], "solo_binds_check") == 0) { SoloBindsCheck(); return PLUGIN_STOP; }
        if (_stricmp(args.argv[0], "solo_report_write") == 0 && args.argc >= 2) { ReportRequest(args.argv[1]); return PLUGIN_STOP; }
        // tests: solo_report_ui testdir | url <url> | map <n> | text <words...> | text hex <utf-8 hex> | ime <utf-8 hex> | send | close
        // - the report window without real keys
        if (_stricmp(args.argv[0], "solo_report_ui") == 0 && args.argc >= 2) { ReportUiTest(args); return PLUGIN_STOP; }
        if (_stricmp(args.argv[0], "solo_after") == 0) { AfterAdd(args); return PLUGIN_STOP; }
        if (_stricmp(args.argv[0], "solo_waitwheel") == 0) { WaitWheelState(); return PLUGIN_STOP; }
        if (_stricmp(args.argv[0], "solo_perf_begin") == 0) { g_perfMax = g_perfSum = 0; g_perfN = g_perfSlow = 0; g_perfOn = true; return PLUGIN_STOP; }
        if (_stricmp(args.argv[0], "solo_perf_end") == 0) {
            char line[200];
            _snprintf_s(line, sizeof(line), _TRUNCATE, "echo [SOLO-PERF] frames %d max %.1f ms avg %.1f ms over33ms %d\n",
                g_perfN, g_perfMax, g_perfN ? g_perfSum / g_perfN : 0.0, g_perfSlow);
            g_perfOn = false; ServerCommand(line); return PLUGIN_STOP;
        }
        if (_stricmp(args.argv[0], "solo_progress_set") == 0) { ProgressSet(args); return PLUGIN_STOP; }
        if (_stricmp(args.argv[0], "solo_rate_requested") == 0) {
            const DWORD at = GetTickCount() + 2500;
            g_rateFallbackAt = at ? at : 1;
            Log("workshop: RequestMapRating received");
            return PLUGIN_STOP;
        }
        // the rest reads the players' own commands for the bot: outside solo play they are the game's alone
        if (!g_soloActive) return PLUGIN_CONTINUE;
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
        // a stacked ping, now done: "solo_pingshow signify <...>" (the human's own words from when it was stacked), sent as
        // the bot's (cmd2), is turned into that signify and handed on to the game - not to the script. The game shows it
        // as the partner's ping: the marker and sound, and for the human the partner's icon over the spot (the server's
        // AddLocator message, which the human's client draws for pings that are not its own).
        if (_stricmp(args.argv[0], "solo_pingshow") == 0) {
            if (args.argc < 3 || _stricmp(args.argv[1], "signify") != 0) return PLUGIN_STOP;
            CCommand& a = const_cast<CCommand&>(args);
            for (int i = 0; i + 1 < a.argc; i++) a.argv[i] = a.argv[i + 1];
            a.argc--;
            // the full text without "solo_pingshow ", and ArgS() past "signify "
            const int cut = a.argv0size;
            if (cut > 0 && cut < (int)sizeof(a.argSBuffer)) {
                memmove(a.argSBuffer, a.argSBuffer + cut, sizeof(a.argSBuffer) - cut);
                const char* s = a.argSBuffer;
                while (*s && *s != ' ' && *s != '\t') s++;
                while (*s == ' ' || *s == '\t') s++;
                a.argv0size = (int)(s - a.argSBuffer);
            }
            return PLUGIN_CONTINUE;
        }
        // CoopPingTool(<?>,<surface: 2 portalable / 1 not>) is sent for every ping;
        // "signify <command> <int> <x y z> <...>" carries the radial menu choice (move_here, portal_place_floor, ...).
        if (_strnicmp(args.argv[0], "CoopPingTool", 12) != 0 && _stricmp(args.argv[0], "signify") != 0)
            return PLUGIN_CONTINUE;
        FixSignify(const_cast<CCommand&>(args));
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
        // the wait's seconds from the wheel (stacking only; 0: none set - the script's own 3 s)
        if (args.argc > 1 && _stricmp(args.argv[0], "signify") == 0 && _stricmp(args.argv[1], "countdown") == 0) {
            const int w = g_signifyWait;
            g_signifyWait = 0;
            char wl[64];
            _snprintf_s(wl, sizeof(wl), _TRUNCATE, "script ::SoloRadialWaitSecs <- %d\n", w >= 1 && w <= 9 ? w : 0);
            ServerCommand(wl);
        }
        // the now key as it was when this ping was sent (solo/stack.nut SoloStackIntercept)
        if (_stricmp(args.argv[0], "signify") == 0)
            ServerCommand(NowForSignify() ? "script ::SoloRadialNow <- 1\n" : "script ::SoloRadialNow <- 0\n");
        // a quick ping made into an action (SignifyFunnelRadial; solo/radial.nut SoloOnRadial)
        if (_stricmp(args.argv[0], "signify") == 0) {
            ServerCommand(g_signifyAuto ? "script ::SoloRadialAuto <- 1\n" : "script ::SoloRadialAuto <- 0\n");
            g_signifyAuto = false;
        }
        _snprintf_s(line, sizeof(line), _TRUNCATE, "script if (\"SoloOnRadial\" in getroottable()) SoloOnRadial(%d, \"%s\")\n", g_cmdClient, raw);
        ServerCommand(line);
        // (stacking: the game shows the ping as always - a wait only its seconds, PartnerPing; the bot's ping comes when
        // the bot does it: solo_pingshow)
        // The bot dies (bot_die): the game does not know the command and would put its floor mark under it, as under a
        // countdown. Its icon is the menu's own draw on the human's screen (ShowPing), so the game gets nothing.
        if (args.argc > 1 && _stricmp(args.argv[0], "signify") == 0 && _stricmp(args.argv[1], "bot_die") == 0)
            return PLUGIN_STOP;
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
