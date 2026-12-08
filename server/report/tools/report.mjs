// Read a report from D1 (the body is gzip): node tools/report.mjs <id> [--local] > report.txt
// List and search with plain SQL instead, e.g.
//   npx wrangler d1 execute p2alone-reports --remote --command "SELECT id, datetime(created,'unixepoch'), map, version, substr(note,1,80) FROM reports WHERE map = 'mp_coop_doors' ORDER BY id DESC"
import { execFileSync } from "node:child_process";
import { gunzipSync } from "node:zlib";

const id = Number(process.argv[2]);
if (!Number.isInteger(id) || id <= 0) {
  console.error("usage: node tools/report.mjs <id> [--local]");
  process.exit(1);
}
const where = process.argv.includes("--local") ? "--local" : "--remote";
const shell = process.platform === "win32";   // npx is a .cmd there; the shell splits on spaces, so quote the SQL
const sql = `SELECT hex(body) AS b FROM reports WHERE id = ${id}`;
const out = execFileSync(
  "npx",
  ["wrangler", "d1", "execute", "p2alone-reports", where, "--json", "--command", shell ? `"${sql}"` : sql],
  { encoding: "utf8", shell, maxBuffer: 64 * 1024 * 1024, stdio: ["ignore", "pipe", "inherit"] },
);
const rows = JSON.parse(out)[0].results;
if (rows.length === 0) {
  console.error(`no report #${id}`);
  process.exit(1);
}
if (!rows[0].b) {
  console.error(`report #${id} has no body (cleared; Discord has the copy)`);
  process.exit(1);
}
process.stdout.write(gunzipSync(Buffer.from(rows[0].b, "hex")));
