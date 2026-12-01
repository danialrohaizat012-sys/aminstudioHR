// Nightly backup of Amin Studio HR.
//
// Copies every data table into one gzipped JSON file in the private
// `backups` bucket (backups/YYYY-MM-DD.json.gz, Malaysia date) and deletes
// files older than KEEP_DAYS. Called every night by pg_cron (header
// x-backup-key = BACKUP_KEY secret) or on demand by a signed-in manager.
// PIN hashes are not backed up: after a restore, staff simply create new PINs.

import { createClient } from "jsr:@supabase/supabase-js@2";

const url = Deno.env.get("SUPABASE_URL")!;
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const backupKey = Deno.env.get("BACKUP_KEY") ?? "";
const db = createClient(url, serviceKey, { auth: { persistSession: false } });

const TABLES = [
  "settings", "employees", "requests", "attendance", "announcements", "payruns", "payslips",
  "adjustments", "roster", "jobs", "audit",
];
const KEEP_DAYS = 35;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-backup-key",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const reply = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

async function isManager(req: Request) {
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!token) return false;
  const { data } = await db.auth.getUser(token);
  if (!data.user) return false;
  const { data: e } = await db.from("employees").select("is_admin").eq("auth_user_id", data.user.id)
    .eq("active", true).maybeSingle();
  return e?.is_admin === true;
}

async function dumpTable(table: string) {
  const rows: unknown[] = [];
  for (let from = 0; ; from += 1000) {
    const { data, error } = await db.from(table).select("*").range(from, from + 999);
    if (error) throw new Error(`${table}: ${error.message}`);
    rows.push(...(data ?? []));
    if (!data || data.length < 1000) break;
  }
  return rows;
}

async function gzip(text: string) {
  const stream = new Blob([text]).stream().pipeThrough(new CompressionStream("gzip"));
  return new Uint8Array(await new Response(stream).arrayBuffer());
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const fromCron = backupKey !== "" && req.headers.get("x-backup-key") === backupKey;
  if (!fromCron && !(await isManager(req))) return reply({ error: "Tidak dibenarkan." }, 403);
  try {
    const tables: Record<string, unknown[]> = {};
    const counts: Record<string, number> = {};
    for (const t of TABLES) {
      tables[t] = await dumpTable(t);
      counts[t] = tables[t].length;
    }
    const now = new Date();
    const myt = new Date(now.getTime() + 8 * 3600 * 1000).toISOString().slice(0, 10);
    const name = `${myt}.json.gz`;
    const body = await gzip(JSON.stringify({ app: "amin-studio-hr", version: 1, createdAt: now.toISOString(), counts, tables }));
    const { error } = await db.storage.from("backups").upload(name, body, { contentType: "application/gzip", upsert: true });
    if (error) throw new Error(error.message);

    // Keep the last KEEP_DAYS days.
    const { data: files } = await db.storage.from("backups").list("", { limit: 1000 });
    const cutoff = new Date(now.getTime() - KEEP_DAYS * 86400 * 1000).toISOString().slice(0, 10);
    const old = (files ?? []).map((f) => f.name).filter((n) => /^\d{4}-\d{2}-\d{2}\.json\.gz$/.test(n) && n.slice(0, 10) < cutoff);
    if (old.length) await db.storage.from("backups").remove(old);

    return reply({ ok: true, file: name, bytes: body.length, counts, removed: old.length });
  } catch (err) {
    return reply({ error: String((err as Error).message ?? err) }, 500);
  }
});
