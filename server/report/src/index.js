// Portal 2 Alone bug report server.
//
// POST /v1/report   body: the report text (UTF-8, what the F8 window's Save writes to solo_report.txt)
//                   headers: X-Solo-Version (the mod's version), X-Solo-Lang (ko / en)
//   200 {"ok":true,"id":142}   kept; the game shows the number to the player
//   400 bad report, 413 too big, 429 too many from this address, 503 too many today (all of them)
//
// The report goes into D1 (reports, the text gzip-compressed) and to Discord (DISCORD_WEBHOOK secret) with the text
// attached. Nothing in the DLL is secret, so the guards are on this side:
//   - size: 1 MB received (a real report is 250-400 KB), 192 KB stored
//   - shape: the report's header and Map line, and it must compress like a log (random filler does not)
//   - rate: 5 per address per 10 minutes, 200 reports and 50 MB stored per 24 hours for everyone
//   - space: a daily cron clears the oldest bodies once the stored total passes 400 MB (D1's free limit is 500 MB)
// The address is never stored: only a hash of it with the day, for the per-address limit.

const MAX_BYTES = 1024 * 1024;          // received
const MAX_STORED = 192 * 1024;          // compressed
const MIN_RATIO = 3;                    // a log compresses 8-10x; below 3x it is not a log ...
const RATIO_FROM = 64 * 1024;           // ... checked from this size (a short report compresses less)
const PER_ADDRESS = 5;                  // reports from one address ...
const PER_ADDRESS_SECONDS = 600;        // ... per 10 minutes
const PER_DAY = 200;                    // all reports in 24 hours
const PER_DAY_STORED = 50 * 1024 * 1024; // all stored bytes in 24 hours
const PRUNE_ABOVE = 400 * 1024 * 1024;  // the cron clears the oldest bodies above this ...
const PRUNE_TO = 350 * 1024 * 1024;     // ... down to this
const NOTE_KEEP = 4000;                 // characters of the note kept in its own column

const json = (status, obj) =>
  new Response(JSON.stringify(obj), { status, headers: { "content-type": "application/json" } });

async function sha256Hex(text) {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function gzip(text) {
  const stream = new Blob([text]).stream().pipeThrough(new CompressionStream("gzip"));
  return new Uint8Array(await new Response(stream).arrayBuffer());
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
  const payload = {
    username: "Portal 2 Alone",
    allowed_mentions: { parse: [] },   // a note with @everyone pings nobody
    embeds: [
      {
        title: `Bug report #${id}`,
        description: info.note ? clip(info.note, 3500) : "_(no note)_",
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

  // the cheap checks first, before compressing
  const recent = await env.DB.prepare("SELECT COUNT(*) AS n FROM reports WHERE ip_hash = ? AND created > ?")
    .bind(ipHash, now - PER_ADDRESS_SECONDS).first("n");
  if (recent >= PER_ADDRESS) return json(429, { ok: false, error: "too many" });
  const today = await env.DB.prepare("SELECT COUNT(*) AS n, COALESCE(SUM(stored), 0) AS bytes FROM reports WHERE created > ?")
    .bind(now - 86400).first();
  if (today.n >= PER_DAY || today.bytes >= PER_DAY_STORED) return json(503, { ok: false, error: "too many today" });

  const packed = await gzip(body);
  if (packed.byteLength > MAX_STORED) return json(413, { ok: false, error: "too big" });
  if (buf.byteLength >= RATIO_FROM && packed.byteLength * MIN_RATIO > buf.byteLength)
    return json(400, { ok: false, error: "not a report" });

  const info = {
    map: mapInfo.map,
    other: mapInfo.other,
    note: reportNote(body),
    version: clip((request.headers.get("x-solo-version") || "").replace(/[^\w.\-+ ]/g, ""), 32),
    lang: clip((request.headers.get("x-solo-lang") || "").replace(/[^a-z]/g, ""), 8),
  };
  const row = await env.DB.prepare(
    "INSERT INTO reports (created, ip_hash, version, lang, map, note, size, stored, body) " +
      "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id",
  ).bind(now, ipHash, info.version, info.lang, info.map, clip(info.note, NOTE_KEEP), buf.byteLength,
    packed.byteLength, packed).first();
  const id = row.id;
  ctx.waitUntil(postDiscord(env, id, info, body).catch((e) => console.log(`discord: ${e}`)));
  return json(200, { ok: true, id });
}

// Clear the oldest bodies (the rows stay) once the stored total passes PRUNE_ABOVE. Discord keeps a copy of each.
async function prune(env) {
  const total = await env.DB.prepare("SELECT COALESCE(SUM(stored), 0) AS n FROM reports").first("n");
  if (total <= PRUNE_ABOVE) return;
  const { results } = await env.DB.prepare("SELECT id, stored FROM reports WHERE body IS NOT NULL ORDER BY id").all();
  let left = total, upTo = 0;
  for (const r of results) {
    if (left <= PRUNE_TO) break;
    left -= r.stored;
    upTo = r.id;
  }
  await env.DB.prepare("UPDATE reports SET body = NULL, stored = 0 WHERE id <= ? AND body IS NOT NULL").bind(upTo).run();
  console.log(`prune: ${total} -> ${left} bytes, bodies up to #${upTo} cleared`);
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
  async scheduled(event, env, ctx) {
    ctx.waitUntil(prune(env));
  },
};
