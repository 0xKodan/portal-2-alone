// nutc: compile-only syntax check for Squirrel 2.2 (Portal 2 VScript) files.
// Usage: nutc <file.nut>...   Prints "file(line,col): error" per failure; exit code = failed file count.
// Built by tools/nutcheck.ps1 against the Squirrel 2.2.3 stable sources.
#include <stdio.h>
#include <stdlib.h>
#include <squirrel.h>

static int g_failed = 0;

static void CompileError(HSQUIRRELVM, const SQChar *desc, const SQChar *source, SQInteger line, SQInteger column)
{
    printf("%s(%d,%d): %s\n", source, (int)line, (int)column, desc);
    g_failed++;
}

static void PrintFunc(HSQUIRRELVM, const SQChar *, ...) {}

int main(int argc, char **argv)
{
    HSQUIRRELVM v = sq_open(1024);
    sq_setprintfunc(v, PrintFunc);
    sq_setcompilererrorhandler(v, CompileError);
    int files = 0;
    for (int i = 1; i < argc; i++) {
        FILE *f = fopen(argv[i], "rb");
        if (!f) { printf("%s(0,0): cannot open\n", argv[i]); g_failed++; continue; }
        fseek(f, 0, SEEK_END);
        long n = ftell(f);
        fseek(f, 0, SEEK_SET);
        char *buf = (char *)malloc(n + 1);
        n = (long)fread(buf, 1, n, f);
        fclose(f);
        long start = (n >= 3 && (unsigned char)buf[0] == 0xEF && (unsigned char)buf[1] == 0xBB && (unsigned char)buf[2] == 0xBF) ? 3 : 0;
        SQInteger top = sq_gettop(v);
        sq_compilebuffer(v, buf + start, n - start, argv[i], SQTrue);
        sq_settop(v, top);
        free(buf);
        files++;
    }
    sq_close(v);
    printf("nutc: %d files, %d failed\n", files, g_failed);
    return g_failed;
}
