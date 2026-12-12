// floorgen <Portal 2 folder> <map> [out.nut]: plugin/solo_floors.h as a command line tool, to check it against
// tools/brushfloors.py without the game (tools/floorcheck.ps1). Without out.nut it prints the text.
#include "../../plugin/solo_floors.h"

int main(int argc, char** argv) {
    if (argc < 3) { fprintf(stderr, "usage: floorgen <Portal 2 folder> <map> [out.nut]\n"); return 2; }
    std::string text, log;
    const DWORD t0 = GetTickCount();
    if (!solo_floors::BuildMapNut(argv[1], argv[2], text, log)) { fprintf(stderr, "%s: FAILED (%s)\n", argv[2], log.c_str()); return 1; }
    if (argc >= 4) {
        FILE* f = nullptr;
        if (fopen_s(&f, argv[3], "wb") || !f) { fprintf(stderr, "cannot write %s\n", argv[3]); return 1; }
        fwrite(text.data(), 1, text.size(), f);
        fclose(f);
        fprintf(stderr, "%s: %u ms%s%s\n", argv[2], (unsigned)(GetTickCount() - t0), log.empty() ? "" : " -", log.c_str());
    } else fwrite(text.data(), 1, text.size(), stdout);
    return 0;
}
