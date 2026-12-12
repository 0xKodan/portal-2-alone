// Game code and data the plugin patches or calls, found by byte signature instead of fixed RVAs, so a game update that
// only moves code around (the 2026-12-07 security update rebuilt every binary: same classes, same vtables, every
// function shifted) does not break the plugin. Each entry: the module, a byte pattern (?? = any byte: relocated
// addresses, call/jump displacements) that must match exactly once, and the offset of the point of interest inside it.
// SIG_CODE scans the executable sections, SIG_DATA every section (strings).
//
// Every pattern was checked to match once in both the build before that update and the one after it
// (tools/sigcheck.py reads this table: run it after a game update - a pattern with 0 or 2+ matches is reported, and in
// the game the feature that needs it stays off with a "sig: ... not found" line instead of patching the wrong place).
//
// Line format (tools/sigcheck.py parses it): X(Name, "module.dll", "pattern", offset, SIG_CODE|SIG_DATA)
// (Addresses still named in comments in solo_radial.cpp, such as 0x10363300, are of the build before that update.)
#pragma once

enum SoloSigWhere { SIG_CODE, SIG_DATA };

#define SOLO_SIGS(X) \
    /* client.dll: portal edge flames (C_Prop_Portal, +0x3528 the edge particle) */ \
    X(ClientEdgeRebuild, "client.dll", "55 8B EC 83 EC 10 56 8B F1 8B 86 28 35 00 00", 0, SIG_CODE) \
    X(ClientEdgeStop, "client.dll", "56 8B F1 8B 86 28 35 00 00 85 C0 74 ??", 0, SIG_CODE) \
    /* client.dll: the player reset's ss_force_primary_fullscreen command and the two view convars */ \
    X(ViewResetCall, "client.dll", "8B 01 8B 50 1C FF D2 8B 8E 30 1E 00 00", 0, SIG_CODE) \
    X(ViewFullscreenConVar, "client.dll", "8B 0D ?? ?? ?? ?? 83 79 30 00 74 ?? 8B 06 8D 04 80", 2, SIG_CODE) \
    X(ViewPipConVar, "client.dll", "A1 ?? ?? ?? ?? 3B 50 30 0F 8F ?? ?? ?? ?? 8B 06 8B 4D 0C 8B 55 10", 1, SIG_CODE) \
    /* lobby_select_day's day limit (cmp esi, 5) */ \
    X(DayLimitClient, "client.dll", "8B F0 83 C4 04 83 FE 05 77 ?? 39 77 50", 0, SIG_CODE) \
    X(DayLimitServer, "server.dll", "8B F0 83 C4 04 83 FE 05 77 ?? 39 B3 5C 02 00 00", 0, SIG_CODE) \
    /* client.dll: the ping menu's trace and context (radial menu) */ \
    X(FunnelTraceSite, "client.dll", "66 83 4D E2 20 89 45 EC 6A 00 8D 45 88", 0, SIG_CODE) \
    X(FunnelMenuSite, "client.dll", "8D 4D A0 51 E8 ?? ?? ?? ?? 83 C4 04 68 04 01 00 00", 0, SIG_CODE) \
    X(FunnelLoopSite, "client.dll", "33 FF 39 3D ?? ?? ?? ?? 0F 8E ?? ?? ?? ?? F3 0F 10 45 B4 F3 0F 10 4D B0", 0, SIG_CODE) \
    X(FunnelList, "client.dll", "A1 ?? ?? ?? ?? 8B 04 88 85 C0 74 ?? 8D 98 74 F5 FF FF", 1, SIG_CODE) \
    X(AfterFunnelLoop, "client.dll", "33 FF 39 3D ?? ?? ?? ?? 0F 8E ?? ?? ?? ?? 8B 0D ?? ?? ?? ?? 8B 34 B9 85 F6", 0, SIG_CODE) \
    X(PortalBranchSite, "client.dll", "85 FF 74 ?? 8B CF E8 ?? ?? ?? ?? 84 C0 74 ?? 83 BD 78 FF FF FF 00", 0, SIG_CODE) \
    X(FunnelMenuReady, "client.dll", "8B 75 FC 8B 4B 0C 51 8D 95 7C FF FF FF", 0, SIG_CODE) \
    X(CatapultMenuSite, "client.dll", "83 7D EC 00 0F 84 ?? ?? ?? ?? 8D 4D A0 E8 ?? ?? ?? ?? 84 C0", 0, SIG_CODE) \
    X(CatapultMenuReady, "client.dll", "8B 4B 0C 51 8D 95 7C FF FF FF 52 8D 45 94", 0, SIG_CODE) \
    X(ResolveRadial, "client.dll", "53 8B DC 83 EC 08 83 E4 F0 83 C4 04 55 8B 6B 04 89 6C 24 04 8B EC 81 EC F8 02 00 00 56 57", 0, SIG_CODE) \
    X(SetupRadial, "client.dll", "55 8B EC 83 EC 10 8B 0D ?? ?? ?? ?? 8B 01 8B 90 FC 01 00 00", 0, SIG_CODE) \
    X(RadialSetupSite, "client.dll", "E8 ?? ?? ?? ?? 83 C4 14 5F B0 01 5E 8B E5 5D 8B E3", 0, SIG_CODE) \
    X(RadialSignify, "client.dll", "55 8B EC 8B 45 08 81 EC 0C 02 00 00", 0, SIG_CODE) \
    X(RadialSignifySite, "client.dll", "E8 ?? ?? ?? ?? 8B CB E8 ?? ?? ?? ?? 85 C0 7E ?? 6A FF E8 ?? ?? ?? ?? 8B F0", 0, SIG_CODE) \
    X(RadialArm, "client.dll", "55 8B EC 53 56 8B 75 08 57 8B F9 83 FE 09", 0, SIG_CODE) \
    X(RadialButtonSetImage, "client.dll", "55 8B EC 56 8B F1 83 BE AC 02 00 00 00", 0, SIG_CODE) \
    X(KeyValuesGetString, "client.dll", "55 8B EC 81 EC 40 02 00 00 53 56 57", 0, SIG_CODE) \
    /* client.dll: the community chamber list's co-op Play (CCommunityMapDialog: starts the online partner flow); */ \
    /* +0x13 calls CBaseModPanel::GetSingleton, +0x1A SetCurrentCommunityMapID, +0x30 the single player Play */ \
    /* (download, then launch at its +0x165), +0x49 the map name of a file */ \
    X(CoopChamberPlay, "client.dll", "55 8B EC 83 EC 10 53 56 8B 75 0C 57 8B 7D 08 56 57 8B D9 E8 ?? ?? ?? ?? 8B C8 E8 ?? ?? ?? ?? A1 ?? ?? ?? ?? 83 78 30 00 74 ?? 6A 00 56 57 8B CB E8", 0, SIG_CODE) \
    /* client.dll: PeTI Workshop map end rating dialog (RateMapDialog) for co-op chambers played solo (no match session): */ \
    /* CUIGameData::OnEvent "OnRequestMapRating" mode==0||mode==2 jne; RateMapDialog::UpdateFooter co-op has-next branch; */ \
    /* RateMapDialog::LaunchNextOrWait mode switch jmp; RateMapDialog::LaunchMap OpenWindow(WT_FADEOUTSTARTGAME) call */ \
    X(RateMapModeCheck, "client.dll", "0B C2 74 ?? E8 ?? ?? ?? ?? 83 B8 CC 02 00 00 00 74 ?? E8 ?? ?? ?? ?? 83 B8 CC 02 00 00 02 75 ??", 30, SIG_CODE) \
    X(RateMapFooterNext, "client.dll", "8B 80 CC 02 00 00 83 F8 03 74 05 83 F8 01 75 0A A0 ?? ?? ?? ?? 88 45 FF EB 17", 9, SIG_CODE) \
    X(RateMapNextJump, "client.dll", "53 8B D9 E8 ?? ?? ?? ?? 8B 80 CC 02 00 00 83 F8 03 0F 87 ?? ?? ?? ?? 56 57 FF 24 85 ?? ?? ?? ??", 25, SIG_CODE) \
    X(RateMapOpenNext, "client.dll", "C7 45 FC 37 00 00 00 E8 ?? ?? ?? ?? 8B C8 E8 ?? ?? ?? ?? 33 C0 89 87 A8 08 00 00 89 87 AC 08 00 00", 14, SIG_CODE) \
    X(DidHitNonWorld, "client.dll", "56 8B F1 83 7E 4C 00 74 ?? 8B 0D ?? ?? ?? ?? 6A 00", 0, SIG_CODE) \
    /* client.dll: drawing pings */ \
    X(LocalPing, "client.dll", "55 8B EC 81 EC 3C 01 00 00 8B 0D ?? ?? ?? ?? 8B 01", 0, SIG_CODE) \
    X(PartnerPingSite, "client.dll", "50 E8 ?? ?? ?? ?? 83 C4 18 5F 5E 5B 8B E5 5D C3", 1, SIG_CODE) \
    X(OwnPingSite, "client.dll", "E8 ?? ?? ?? ?? 83 C4 18 5B 5F 5E 8B E5 5D C2 04 00 68 ?? ?? ?? ??", 0, SIG_CODE) \
    X(LookIconPush, "client.dll", "68 ?? ?? ?? ?? 8D 95 C4 FE FF FF 52 E9 ?? ?? ?? ?? 68 ?? ?? ?? ?? 57 E8 ?? ?? ?? ?? 83 C4 08 85 C0 75 ?? 68 04 01 00 00 68 ?? ?? ?? ?? 8D 85 C4 FE FF FF", 0, SIG_CODE) \
    X(PingMarkFlag, "client.dll", "B3 01 83 C4 0C 8B 7D FC 85 FF 74 ?? 8B 17", 0, SIG_CODE) \
    X(Countdown3Icon, "client.dll", "00 69 63 6F 6E 5F 63 6F 75 6E 74 64 6F 77 6E 5F 33 00", 1, SIG_DATA) \
    /* client.dll: local player, entities */ \
    X(GetLocalPlayer, "client.dll", "55 8B EC 8B 45 08 83 F8 FF 75 ?? 8B 0D ?? ?? ?? ?? 8B 01 8B 90 FC 01 00 00 FF D2 8B 04 85 ?? ?? ?? ??", 0, SIG_CODE) \
    X(EyeVectors, "client.dll", "55 8B EC 56 8B F1 8B 8E 8C 16 00 00 83 F9 FF 74 ?? 8B 15 ?? ?? ?? ?? 8B C1 25 FF FF 00 00 03 C0 8D 44 C2 04 C1 E9 10 39 48 04 75 ?? 8B 08", 0, SIG_CODE) \
    X(EntityList, "client.dll", "8B 89 E4 12 00 00 83 F9 FF 74 ?? 8B 15 ?? ?? ?? ??", 13, SIG_CODE) \
    /* client.dll: HUD (challenge stats box, chat, quick info, stats screen) */ \
    X(GetHud, "client.dll", "55 8B EC 8B 45 08 83 F8 FF 75 ?? 8B 0D ?? ?? ?? ?? 8B 01 8B 90 FC 01 00 00 FF D2 C1 E0 07", 0, SIG_CODE) \
    X(FindHudElement, "client.dll", "55 8B EC 53 8B 5D 08 56 57 8B F1 33 FF 39 7E 28", 0, SIG_CODE) \
    X(IsChallengeMap, "client.dll", "55 8B EC 83 EC 08 53 57 8B F9 8B 0D ?? ?? ?? ?? 89 7D FC", 0, SIG_CODE) \
    X(HudCountRules, "client.dll", "A1 ?? ?? ?? ?? 85 C0 74 ?? 8B 40 70 EB ?? 8B 87 CC 23 00 00", 0, SIG_CODE) \
    X(HudLeaderboardJump, "client.dll", "0F 84 ?? ?? ?? ?? 8B 0D ?? ?? ?? ?? 8B 01 8B 90 E0 01 00 00", 0, SIG_CODE) \
    X(QuickInfoPlayerTest, "client.dll", "85 FF 0F 84 ?? ?? ?? ?? 8B 07 8B 90 C8 03 00 00", 0, SIG_CODE) \
    X(QuickInfoEngineLoad, "client.dll", "8B 0D ?? ?? ?? ?? 8B 01 8B 90 FC 01 00 00 FF D2 50 E8 ?? ?? ?? ?? 8B F8 83 C4 04", 0, SIG_CODE) \
    X(ChatNameLine, "client.dll", "6A 02 57 FF D0 83 C4 10 8D 4D D4 E8 ?? ?? ?? ??", 0, SIG_CODE) \
    /* server.dll */ \
    X(LaserStrikeThink, "server.dll", "55 8B EC 83 EC 2C 53 56 8B D9 8B 0D ?? ?? ?? ??", 0, SIG_CODE) \
    X(BridgePaintPower, "server.dll", "55 8B EC 8B 45 08 F3 0F 10 00 F3 0F 5C 41 D8", 0, SIG_CODE) \
    X(BridgeWallVt, "server.dll", "C7 06 ?? ?? ?? ?? C7 86 BC 03 00 00 ?? ?? ?? ?? C7 07 ?? ?? ?? ?? 8D 86 E8 03 00 00", 2, SIG_CODE) \
    X(BridgePaintableVt, "server.dll", "C7 86 BC 03 00 00 ?? ?? ?? ?? C7 07 ?? ?? ?? ?? 8D 86 E8 03 00 00", 6, SIG_CODE) \
    X(SetupMove, "server.dll", "55 8B EC 83 EC 60 53 56 8B 75 14 8A 06", 0, SIG_CODE) \
    X(SetupMoveCall, "server.dll", "E8 ?? ?? ?? ?? D9 43 18 8B 55 14 D9 9E B4 0E 00 00", 0, SIG_CODE) \
    X(PortalPlayerPickup, "server.dll", "55 8B EC 56 57 8B F1 E8 ?? ?? ?? ?? 8B 7D 08 3B C7", 0, SIG_CODE) \
    X(PortalPlayerForceDrop, "server.dll", "55 8B EC 83 EC 14 56 8B F1 80 BE 30 16 00 00 00", 0, SIG_CODE) \
    /* server.dll: the hub scoreboard's numbers (CPortalMPStats, made per map: mov eax, [g_pStats] of its getter; and */ \
    /* its network array accessor: marks the stats entity changed, returns &array[i]) */ \
    X(MpStatsGlobal, "server.dll", "A1 ?? ?? ?? ?? 85 C0 75 25 68 18 02 00 00 E8", 1, SIG_CODE) \
    X(MpStatsModify, "server.dll", "55 8B EC A1 ?? ?? ?? ?? 56 8B F1 85 C0 74 ?? 80 78 58 00 74 ?? 80 48 5C 01 8B 45 08 8D 04 86", 0, SIG_CODE) \
    /* engine.dll: _Host_RunFrame_Sound's S_Update(&audio state) call (signon state 6 picks the state, else null) */ \
    X(SoundUpdateCall, "engine.dll", "83 78 68 06 75 07 68 ?? ?? ?? ?? EB 02 6A 00 E8 ?? ?? ?? ?? 8B 16", 15, SIG_CODE) \
    /* engine.dll: CEngineSoundServices slot 9 IsPlayer(source) and slot 5 GetViewEntity(slot) */ \
    X(SoundIsPlayer, "engine.dll", "55 8B EC 8B 0D ?? ?? ?? ?? 8B 01 8B 50 40 FF D2 84 C0 74 ?? 6A FF E8 ?? ?? ?? ?? 8B 80 D8 00 00 00 40", 0, SIG_CODE) \
    X(SoundViewEntity, "engine.dll", "55 8B EC 8B 45 08 50 E8 ?? ?? ?? ?? 83 C4 04 8B C8 E8 ?? ?? ?? ?? 5D C2 04 00", 0, SIG_CODE) \
    /* vgui2.dll */ \
    X(VguiMouseWheeled, "vgui2.dll", "55 8B EC 8B 81 E8 0C 00 00 53 32 DB", 0, SIG_CODE) \
    /* client.dll: the keyboard/mouse dialog's title string (its constructor pushes it: Options > Play Solo, PatchKbmTitle) */ \
    X(KbmTitleString, "client.dll", "00 23 4C 34 44 33 36 30 55 49 5F 4B 65 79 62 6F 61 72 64 4D 6F 75 73 65 00", 1, SIG_DATA) \
    /* client.dll: BaseModUI's wait screen and message box (the bug report's "saving" and "saved", ReportNoticeFrame): */ \
    /* CUIGameData::Get, OpenWaitScreen(msg, float min time, KeyValues*), CloseWaitScreen(Panel*, msg), */ \
    /* GenericConfirmation::SetUsageData(const Data_t&), and a site that opens the message box (window type 0xC): */ \
    /* the calls to CBaseModPanel::GetSingleton (+7) and OpenWindow(const WINDOW_TYPE&, caller, hidePrevious, KeyValues*) (+14) */ \
    X(UiGameDataGet, "client.dll", "A1 ?? ?? ?? ?? 85 C0 75 2D 38 05 ?? ?? ?? ?? 75 25 68 50 01 00 00", 0, SIG_CODE) \
    X(UiOpenWaitScreen, "client.dll", "55 8B EC 83 EC 08 53 56 57 E8 ?? ?? ?? ?? 8B 5D 08 85 C0 74 0F 53 68", 0, SIG_CODE) \
    X(UiCloseWaitScreen, "client.dll", "55 8B EC 56 57 E8 ?? ?? ?? ?? 8B 7D 0C 85 C0 74 0F 57 68 ?? ?? ?? ?? FF 15 ?? ?? ?? ?? 83 C4 08 8D 45 0C 50 C7 45 0C 1E 00 00 00", 0, SIG_CODE) \
    X(UiConfirmSetData, "client.dll", "55 8B EC 56 8B F1 57 8B 7D 08 F3 0F 7E 07 66 0F D6 86 3C 08 00 00", 0, SIG_CODE) \
    X(UiConfirmOpenSite, "client.dll", "C7 45 08 0C 00 00 00 E8 ?? ?? ?? ?? 8B C8 E8 ?? ?? ?? ?? 8B F0 EB 02 33 F6 6A FF", 0, SIG_CODE) \
    /* client.dll: the pause menu's "Exit to main menu" OK callback (void()): closes the pause menu (window 0xE), */ \
    /* gameui_hide, the match session's Exit or disconnect, gameui_activate, CloseAllWindows, OpenFrontScreen (Reset Play Solo) */ \
    X(UiLeaveGame, "client.dll", "55 8B EC 51 8D 45 FC 50 C7 45 FC 0E 00 00 00 E8 ?? ?? ?? ?? 8B C8 E8 ?? ?? ?? ?? 85 C0 74 0C 8B 10 8B C8 8B 82 50 03 00 00 FF D0 E8 ?? ?? ?? ?? C6 80 71 05 00 00 01", 0, SIG_CODE) \
    /* client.dll: the pause menu's multiplayer suffix ("Resource/UI/BaseModUI/%s%s.res" with "InGameMainMenu", "_MP"; */ \
    /* PatchPauseMenuRes points it at the mod's own file) */ \
    X(PauseMenuMpString, "client.dll", "00 5F 4D 50 00", 1, SIG_DATA) \
    /* client.dll: the radial menus' reload (frees the menu file's KeyValues and loads "scripts/RadialMenu.txt" and */ \
    /* "scripts/RadialMenuPlaytest.txt" again, then refreshes both slots' menus; RadialFileSolo points the first push at */ \
    /* the mod's own file while solo play is on) */ \
    X(RadialMenuReload, "client.dll", "8B 0D ?? ?? ?? ?? 56 33 F6 3B CE 74 05 E8 ?? ?? ?? ?? 68 ?? ?? ?? ?? B9 ?? ?? ?? ?? 89 35 ?? ?? ?? ?? E8 ?? ?? ?? ?? 8B 0D ?? ?? ?? ?? 3B CE 74 05 E8 ?? ?? ?? ?? 68", 0, SIG_CODE) \
    /* matchmaking.dll: may this stat or award be written ("Stats and achievements are disabled: cheats turned on in */ \
    /* this app session"): match session -> settings -> GetInt("game/sv_cheats") (AchCheckHook) */ \
    X(MmAchCheck, "matchmaking.dll", "55 8B EC 8B 0D ?? ?? ?? ?? 8B 01 8B 50 30 FF D2 85 C0 74 ?? 8B 10 8B C8 8B 42 04 FF D0 6A 00 68 ?? ?? ?? ??", 0, SIG_CODE) \
    /* client.dll: KeyValues::LoadFromFile(fs, name, pathID, ...) - the Play Solo pages' .res come from memory */ \
    /* client.dll: the key list's Use defaults (BaseModUI keybindings: unbindall, then cfg/config_default.cfg) */ \
    X(KeysUseDefaults, "client.dll", "55 8B EC 81 EC 80 03 00 00 53 56 8B D9 8B 0D ?? ?? ?? ?? 8B 41 04 8B 50 08 6A 00 83 C1 04 68 ?? ?? ?? ?? 68 ?? ?? ?? ?? FF D2 8B F0 85 F6 0F 84 ?? ?? ?? ?? 57 8B CB C6 83 E8 12 00 00 01 E8", 0, SIG_CODE) \
    X(KvLoadFromFile, "client.dll", "55 8B EC 83 EC 40 53 8B 5D 0C 56 57 8B 7D 08 8B 07 8B 50 08 89 4D F0 8B 4D 10 51 68 ?? ?? ?? ?? 53 8B CF FF D2", 0, SIG_CODE)

enum SoloSigId {
#define SOLO_SIG_ID(id, dll, pattern, offset, where) SIG_##id,
    SOLO_SIGS(SOLO_SIG_ID)
#undef SOLO_SIG_ID
    SIG_COUNT
};

struct SoloSigDef { const char* name; const char* dll; const char* pattern; int offset; SoloSigWhere where; };
static const SoloSigDef kSoloSigs[SIG_COUNT] = {
#define SOLO_SIG_DEF(id, dll, pattern, offset, where) { #id, dll, pattern, offset, where },
    SOLO_SIGS(SOLO_SIG_DEF)
#undef SOLO_SIG_DEF
};

static char* g_sigAt[SIG_COUNT];
static signed char g_sigState[SIG_COUNT];   // 0 not looked for yet, 1 found, -1 not found (0 or 2+ matches)
static int g_sigMatches[SIG_COUNT];

static int SigNibble(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    return -1;
}

// matches of the pattern in the module (stops counting at 2); -1: module not loaded (looked for again later)
static int SigScan(const SoloSigDef& d, char** out) {
    HMODULE mod = GetModuleHandleA(d.dll);
    if (!mod) return -1;
    unsigned char bytes[128];
    bool wild[128];
    int n = 0;
    for (const char* p = d.pattern; *p && n < 128;) {
        if (*p == ' ') { p++; continue; }
        if (p[0] == '?') { wild[n] = true; bytes[n++] = 0; p += (p[1] == '?') ? 2 : 1; continue; }
        const int hi = SigNibble(p[0]), lo = p[1] ? SigNibble(p[1]) : -1;
        if (hi < 0 || lo < 0) return 0;
        wild[n] = false;
        bytes[n++] = static_cast<unsigned char>(hi * 16 + lo);
        p += 2;
    }
    int first = 0;
    while (first < n && wild[first]) first++;
    if (n == 0 || first == n) return 0;
    int count = 0;
    char* found = nullptr;
    __try {
        char* base = reinterpret_cast<char*>(mod);
        IMAGE_NT_HEADERS* nt = reinterpret_cast<IMAGE_NT_HEADERS*>(base + reinterpret_cast<IMAGE_DOS_HEADER*>(base)->e_lfanew);
        IMAGE_SECTION_HEADER* s = IMAGE_FIRST_SECTION(nt);
        for (int i = 0; i < nt->FileHeader.NumberOfSections && count < 2; i++, s++) {
            if (d.where == SIG_CODE && !(s->Characteristics & IMAGE_SCN_MEM_EXECUTE)) continue;
            if (!(s->Characteristics & IMAGE_SCN_MEM_READ)) continue;
            unsigned char* p = reinterpret_cast<unsigned char*>(base + s->VirtualAddress);
            const size_t size = s->Misc.VirtualSize;
            if (size < static_cast<size_t>(n)) continue;
            unsigned char* last = p + size - n;   // last possible start
            for (unsigned char* q = p; q <= last && count < 2;) {
                unsigned char* hit = static_cast<unsigned char*>(memchr(q + first, bytes[first], static_cast<size_t>(last - q) + 1));
                if (!hit) break;
                unsigned char* start = hit - first;
                int k = 0;
                while (k < n && (wild[k] || start[k] == bytes[k])) k++;
                if (k == n && ++count == 1) found = reinterpret_cast<char*>(start);
                q = start + 1;
            }
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { return 0; }
    *out = found;
    return count;
}

static void Log(const char* s);

// The point of interest of a signature, or null when its pattern did not match exactly once (the caller leaves the
// feature off). Looked for once, the first time it is asked for.
static char* Sig(SoloSigId id) {
    if (id < 0 || id >= SIG_COUNT) return nullptr;
    if (g_sigState[id] == 0) {
        char* at = nullptr;
        const int count = SigScan(kSoloSigs[id], &at);
        if (count < 0) return nullptr;   // the module is not loaded yet
        g_sigMatches[id] = count;
        if (count == 1) {
            g_sigAt[id] = at + kSoloSigs[id].offset;
            g_sigState[id] = 1;
        } else {
            g_sigState[id] = -1;
            char m[160];
            _snprintf_s(m, sizeof(m), _TRUNCATE, "sig: %s not found in %s (%d matches) - the feature using it stays off",
                        kSoloSigs[id].name, kSoloSigs[id].dll, count);
            Log(m);
        }
    }
    return g_sigState[id] == 1 ? g_sigAt[id] : nullptr;
}

// the 32-bit absolute address an instruction operand at the signature's point holds (a global, a vtable, a string)
static char* SigAbs(SoloSigId id) {
    char* p = Sig(id);
    return p ? *reinterpret_cast<char**>(p) : nullptr;
}

// the target of a rel32 displacement (call, jmp, jcc) whose 4 bytes start at p
static char* RelTarget(char* p) {
    return p ? p + 4 + *reinterpret_cast<int*>(p) : nullptr;
}

// every signature looked for (once per session, on the first co-op map): the ones not found are logged one by one
static void SigResolveAll() {
    static bool done = false;
    if (done) return;
    int found = 0, pending = 0;
    for (int i = 0; i < SIG_COUNT; i++) {
        if (Sig(static_cast<SoloSigId>(i))) found++;
        else if (g_sigState[i] == 0) pending++;
    }
    if (pending) return;   // a module is not loaded yet: again next time
    done = true;
    char m[96];
    _snprintf_s(m, sizeof(m), _TRUNCATE, "sig: %d of %d game signatures found", found, static_cast<int>(SIG_COUNT));
    Log(m);
}
