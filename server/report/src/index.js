// Portal 2 Alone bug report server.
//
// POST /v1/report   body: the report text (UTF-8, what the F8 window's Save writes to solo_report.txt)
//                   headers: X-Solo-Version (the mod's version), X-Solo-Lang (ko / en)
//   200 {"ok":true,"id":142}   kept; the game shows the number to the player
//   400 bad report, 413 too big, 429 too many from this address, 503 too many today (all of them)
//
// The report goes into D1 (reports) and to Discord (DISCORD_WEBHOOK secret) with the text attached. Nothing in the
// DLL is secret, so the guards are on this side: a size cap, the report's own shape, a per-address and a daily limit.
// The address is never stored: only a hash of it with the day, for the per-address limit.

const MAX_BYTES = 1_500_000;     // D1 keeps a row up to 2 MB; a map's log is far smaller
const PER_ADDRESS = 5;           // reports from one address ...
const PER_ADDRESS_SECONDS = 600; // ... per 10 minutes
const PER_DAY = 500;             // all reports in 24 hours

const json = (status, obj) =>
  new Response(JSON.stringify(obj), { status, headers: { "content-type": "application/json" } });

async function sha256Hex(text) {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

// "Map: mp_coop_doors" / "Map: mp_coop_doors (not the map F8 was pressed on)"
function reportMap(body) {
  const m = body.match(/^Map: ([A-Za-z0-9_?]+)(.*)$/m);
  return m ? { map: m[1], other: m[2].trim() !== "" } : null;
}

function reportNote(body) {
  const m = body.match(/Player's note\n-------------\n([\s\S]*?)\n-------------\n/);
  return m ? m[1] : "";
}

const clip = (s, n) => (s.length > n ? s.slice(0, n - 1) + "…" : s);

async function postDiscord(env, id, info, body) {
  if (!env.DISCORD_WEBHOOK) return;
  const note = reportNote(body);
  const payload = {
    username: "Portal 2 Alone",
    allowed_mentions: { parse: [] },   // a note with @everyone pings nobody
    embeds: [
      {
        title: `Bug report #${id}`,
        description: note ? clip(note, 3500) : "_(no note)_",
        color: 0x3b9ad9,
        fields: [
          { name: "Map", value: info.map + (info.other ? " (not the F8 map)" : ""), inline: true },
          { name: "Version", value: info.version || "?", inline: true },
          { name: "Language", value: info.lang || "?", inline: true },
        ],
        timestamp: new Date().toISOString(),
      },
    ],
  };
  const form = new FormData();
  form.append("payload_json", JSON.stringify(payload));
  form.append("files[0]", new Blob([body], { type: "text/plain; charset=utf-8" }), `report-${id}.txt`);
  const r = await fetch(env.DISCORD_WEBHOOK, { method: "POST", body: form });
  if (!r.ok) console.log(`discord: ${r.status} ${await r.text()}`);
}

async function handleReport(request, env, ctx) {
  const declared = Number(request.headers.get("content-length") || 0);
  if (declared > MAX_BYTES) return json(413, { ok: false, error: "too big" });
  const buf = await request.arrayBuffer();
  if (buf.byteLength === 0) return json(400, { ok: false, error: "empty" });
  if (buf.byteLength > MAX_BYTES) return json(413, { ok: false, error: "too big" });
  let body;
  try {
    body = new TextDecoder("utf-8", { fatal: true }).decode(buf);
  } catch {
    return json(400, { ok: false, error: "not utf-8" });
  }
  body = body.replace(/\r\n/g, "\n");
  const mapInfo = body.startsWith("Portal 2 Alone bug report") ? reportMap(body) : null;
  if (!mapInfo) return json(400, { ok: false, error: "not a report" });

  const now = Math.floor(Date.now() / 1000);
  const day = new Date().toISOString().slice(0, 10);
  const ip = request.headers.get("cf-connecting-ip") || "local";
  const ipHash = (await sha256Hex(`${day}|${ip}`)).slice(0, 32);

  const recent = await env.DB.prepare("SELECT COUNT(*) AS n FROM reports WHERE ip_hash = ? AND created > ?")
    .bind(ipHash, now - PER_ADDRESS_SECONDS).first("n");
  if (recent >= PER_ADDRESS) return json(429, { ok: false, error: "too many" });
  const today = await env.DB.prepare("SELECT COUNT(*) AS n FROM reports WHERE created > ?").bind(now - 86400).first("n");
  if (today >= PER_DAY) return json(503, { ok: false, error: "too many today" });

  const info = {
    map: mapInfo.map,
    other: mapInfo.other,
    version: clip((request.headers.get("x-solo-version") || "").replace(/[^\w.\-+ ]/g, ""), 32),
    lang: clip((request.headers.get("x-solo-lang") || "").replace(/[^a-z]/g, ""), 8),
  };
  const row = await env.DB.prepare(
    "INSERT INTO reports (created, ip_hash, version, lang, map, size, body) VALUES (?, ?, ?, ?, ?, ?, ?) RETURNING id",
  ).bind(now, ipHash, info.version, info.lang, info.map, buf.byteLength, body).first();
  const id = row.id;
  ctx.waitUntil(postDiscord(env, id, info, body).catch((e) => console.log(`discord: ${e}`)));
  return json(200, { ok: true, id });
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (url.pathname === "/v1/report") {
      if (request.method !== "POST") return json(405, { ok: false, error: "POST only" });
      try {
        return await handleReport(request, env, ctx);
      } catch (e) {
        console.log(`report: ${e && e.stack ? e.stack : e}`);
        return json(500, { ok: false, error: "server error" });
      }
    }
    return new Response("Portal 2 Alone bug report server\n", { status: 404 });
  },
};
