// Bug report upload: POSTs the report text (what the F8 window's Save builds) to the report server
// (server/report, a Cloudflare Worker) on a thread of its own, so the game never waits on the network.
// Included by solo_radial.cpp (one translation unit). Nothing here logs from the thread: the caller polls and logs.
//
//   ReportUploadStart(text, "ko")       start (false: one already running, or no thread)
//   ReportUploadPoll(&status, &id)      0 still running, 1 done: status = HTTP status (0: no answer, see err), id = the
//                                       server's report number (0: none)
//
// Server answer: 200 {"ok":true,"id":142}; 400 not a report, 413 too big, 429 too many from this address, 503 too many
// today, 5xx server trouble.
#pragma once
#include <winhttp.h>
#pragma comment(lib, "winhttp.lib")

// the server (the Worker "p2alone-report" on the mod's own Cloudflare account); tests point it elsewhere
// (solo_report_ui url <url>, e.g. a local "wrangler dev")
static const wchar_t* kReportUrlDefault = L"https://p2alone-report.SUBDOMAIN.workers.dev/v1/report";
static std::wstring g_reportUploadUrl = kReportUrlDefault;

// the mod's build date as its version ("2026-12-09"): the server shows it next to each report
static std::string ReportBuildVersion() {
    static const char* kMonths = "JanFebMarAprMayJunJulAugSepOctNovDec";
    const char* d = __DATE__;   // "Dec  9 2026"
    char mon[4] = { d[0], d[1], d[2], 0 };
    const char* at = strstr(kMonths, mon);
    char out[16];
    _snprintf_s(out, sizeof(out), _TRUNCATE, "%s-%02d-%02d", d + 7, at ? (int)(at - kMonths) / 3 + 1 : 0, atoi(d + 4));
    return out;
}

struct ReportUploadJob { std::string body; std::wstring url, headers; };
static volatile LONG g_uploadState = 0;   // 0 idle, 1 running, 2 done
static int g_uploadStatus = 0, g_uploadId = 0;
static DWORD g_uploadErr = 0;

static DWORD WINAPI ReportUploadThread(LPVOID param) {
    ReportUploadJob* job = static_cast<ReportUploadJob*>(param);
    int status = 0, id = 0;
    DWORD err = 0;
    wchar_t host[256] = { 0 }, path[1024] = { 0 };
    URL_COMPONENTS uc = { sizeof(uc) };
    uc.lpszHostName = host; uc.dwHostNameLength = 256;
    uc.lpszUrlPath = path; uc.dwUrlPathLength = 1024;
    HINTERNET s = nullptr, c = nullptr, r = nullptr;
    if (WinHttpCrackUrl(job->url.c_str(), 0, 0, &uc) &&
        (s = WinHttpOpen(L"Portal2Alone-report/1", WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0)) != nullptr) {
        WinHttpSetTimeouts(s, 5000, 5000, 10000, 10000);   // resolve, connect, send, receive (ms)
        c = WinHttpConnect(s, host, uc.nPort, 0);
        r = c ? WinHttpOpenRequest(c, L"POST", path, nullptr, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES,
                                   uc.nScheme == INTERNET_SCHEME_HTTPS ? WINHTTP_FLAG_SECURE : 0) : nullptr;
        if (r && WinHttpSendRequest(r, job->headers.c_str(), (DWORD)-1L, (LPVOID)job->body.data(), (DWORD)job->body.size(),
                                    (DWORD)job->body.size(), 0) && WinHttpReceiveResponse(r, nullptr)) {
            DWORD code = 0, size = sizeof(code);
            WinHttpQueryHeaders(r, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, WINHTTP_HEADER_NAME_BY_INDEX, &code, &size, WINHTTP_NO_HEADER_INDEX);
            status = (int)code;
            std::string resp;
            char buf[1024];
            DWORD n = 0;
            while (resp.size() < 4096 && WinHttpReadData(r, buf, sizeof(buf), &n) && n) resp.append(buf, n);
            size_t at = resp.find("\"id\":");
            if (status == 200 && at != std::string::npos) id = atoi(resp.c_str() + at + 5);
        } else err = GetLastError();
    } else err = GetLastError();
    if (r) WinHttpCloseHandle(r);
    if (c) WinHttpCloseHandle(c);
    if (s) WinHttpCloseHandle(s);
    delete job;
    g_uploadStatus = status;
    g_uploadId = id;
    g_uploadErr = err;
    InterlockedExchange(&g_uploadState, 2);
    return 0;
}

static bool ReportUploadStart(const std::string& text, const char* lang) {
    if (g_uploadState == 1) return false;
    ReportUploadJob* job = new ReportUploadJob;
    job->body = text;
    job->url = g_reportUploadUrl;
    const std::string v = ReportBuildVersion();
    job->headers = L"Content-Type: text/plain; charset=utf-8\r\nX-Solo-Version: " + std::wstring(v.begin(), v.end()) +
                   L"\r\nX-Solo-Lang: " + std::wstring(lang, lang + strlen(lang)) + L"\r\n";
    g_uploadStatus = 0; g_uploadId = 0; g_uploadErr = 0;
    InterlockedExchange(&g_uploadState, 1);
    HANDLE t = CreateThread(nullptr, 0, ReportUploadThread, job, 0, nullptr);
    if (!t) { delete job; InterlockedExchange(&g_uploadState, 0); return false; }
    CloseHandle(t);
    return true;
}

static int ReportUploadPoll(int* status, int* id) {
    if (g_uploadState != 2) return 0;
    *status = g_uploadStatus;
    *id = g_uploadId;
    InterlockedExchange(&g_uploadState, 0);
    return 1;
}
