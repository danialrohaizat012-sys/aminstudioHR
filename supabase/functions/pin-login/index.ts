// Sign-in with a 6-digit PIN for Amin Studio HR.
//
// PIN hashes are kept in public.pin_auth, which clients cannot read. This
// function checks the PIN (salted, peppered SHA-256), locks an account for 5
// minutes after 5 wrong tries, and then returns a normal Supabase session.
// Each employee's Supabase Auth password is derived from a server secret, so
// nobody can sign in without going through this check.
//
// Actions (POST JSON):
//   login     {empId, pin}
//   create    {empId, pin}                 first sign-in: choose a PIN
//   change    {oldPin, newPin}             signed in (Authorization header)
//   reset     {empId}                      manager clears someone's PIN
//   bootstrap {employee, settings, pin, setupCode}   empty database: first manager

import { createClient } from "jsr:@supabase/supabase-js@2";

const url = Deno.env.get("SUPABASE_URL")!;
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
const pepper = Deno.env.get("PIN_PEPPER")!;
const db = createClient(url, serviceKey, { auth: { persistSession: false } });

const MAX_TRIES = 5;
const LOCK_MINUTES = 5;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const reply = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
const fail = (error: string, status = 400) => reply({ error }, status);

const enc = new TextEncoder();
async function sha256(s: string) {
  const d = await crypto.subtle.digest("SHA-256", enc.encode(s));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
async function hmac(msg: string) {
  const k = await crypto.subtle.importKey("raw", enc.encode(pepper), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const s = await crypto.subtle.sign("HMAC", k, enc.encode(msg));
  return btoa(String.fromCharCode(...new Uint8Array(s)));
}
const pinHash = (salt: string, pin: string) => sha256(`${pepper}:${salt}:${pin}`);
function newSalt() {
  const b = crypto.getRandomValues(new Uint8Array(16));
  return [...b].map((x) => x.toString(16).padStart(2, "0")).join("");
}
function weakPin(pin: string): string | null {
  if (!/^\d{6}$/.test(pin)) return "PIN mesti 6 digit.";
  if (/^(\d)\1{5}$/.test(pin) || "0123456789".includes(pin) || "9876543210".includes(pin)) {
    return "PIN terlalu mudah diteka. Elak nombor berulang atau berturutan.";
  }
  return null;
}

type Emp = { id: string; auth_user_id: string | null; is_admin: boolean; active: boolean };

async function employee(id: string): Promise<Emp | null> {
  const { data } = await db.from("employees").select("id, auth_user_id, is_admin, active").eq("id", id).maybeSingle();
  return data as Emp | null;
}

/** The signed-in caller, from the Authorization header. */
async function caller(req: Request): Promise<Emp | null> {
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!token) return null;
  const { data } = await db.auth.getUser(token);
  if (!data.user) return null;
  const { data: e } = await db.from("employees").select("id, auth_user_id, is_admin, active")
    .eq("auth_user_id", data.user.id).eq("active", true).maybeSingle();
  return e as Emp | null;
}

/** Supabase Auth user for an employee, created on first use. */
async function credentials(e: Emp) {
  const email = `${e.id.toLowerCase().replace(/[^a-z0-9]/g, "")}@staff.aminstudio-hr.app`;
  const password = await hmac(`user:${e.id}`);
  let uid = e.auth_user_id;
  if (!uid) {
    const { data, error } = await db.auth.admin.createUser({
      email, password, email_confirm: true, user_metadata: { emp_id: e.id },
    });
    uid = data?.user?.id ?? null;
    if (error || !uid) {
      // Already exists (e.g. employee re-created): find it and reset its password.
      const { data: list } = await db.auth.admin.listUsers({ page: 1, perPage: 1000 });
      uid = list?.users.find((u) => u.email === email)?.id ?? null;
      if (!uid) throw new Error(error?.message ?? "Tidak dapat mencipta akaun");
      await db.auth.admin.updateUserById(uid, { password });
    }
    await db.from("employees").update({ auth_user_id: uid }).eq("id", e.id);
  }
  return { email, password };
}

async function session(e: Emp) {
  const { email, password } = await credentials(e);
  const c = createClient(url, anonKey, { auth: { persistSession: false } });
  const { data, error } = await c.auth.signInWithPassword({ email, password });
  if (error || !data.session) throw new Error(error?.message ?? "Log masuk gagal");
  return reply({
    access_token: data.session.access_token,
    refresh_token: data.session.refresh_token,
    expires_in: data.session.expires_in,
    empId: e.id,
  });
}

async function setPin(empId: string, pin: string) {
  const salt = newSalt();
  await db.from("pin_auth").upsert({ emp_id: empId, salt, hash: await pinHash(salt, pin), failed: 0, locked_until: null });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return fail("POST sahaja", 405);
  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return fail("Permintaan tidak sah.");
  }
  try {
    switch (body.action) {
      case "login": {
        const e = await employee(String(body.empId ?? ""));
        if (!e || !e.active) return fail("Akaun tidak aktif.", 403);
        const { data: pa } = await db.from("pin_auth").select("*").eq("emp_id", e.id).maybeSingle();
        if (!pa?.hash) return fail("needs_pin", 409);
        if (pa.locked_until && new Date(pa.locked_until) > new Date()) {
          const m = Math.ceil((new Date(pa.locked_until).getTime() - Date.now()) / 60000);
          return fail(`Terlalu banyak cubaan salah. Cuba lagi dalam ${m} minit.`, 429);
        }
        if ((await pinHash(pa.salt, String(body.pin ?? ""))) !== pa.hash) {
          const n = (pa.failed ?? 0) + 1;
          if (n >= MAX_TRIES) {
            await db.from("pin_auth").update({
              failed: 0, locked_until: new Date(Date.now() + LOCK_MINUTES * 60000).toISOString(),
            }).eq("emp_id", e.id);
            return fail(`PIN salah ${MAX_TRIES} kali. Akaun dikunci ${LOCK_MINUTES} minit.`, 429);
          }
          await db.from("pin_auth").update({ failed: n }).eq("emp_id", e.id);
          return fail(`PIN salah. ${MAX_TRIES - n} cubaan lagi.`, 401);
        }
        await db.from("pin_auth").update({ failed: 0, locked_until: null }).eq("emp_id", e.id);
        return await session(e);
      }

      case "create": {
        const e = await employee(String(body.empId ?? ""));
        if (!e || !e.active) return fail("Akaun tidak aktif.", 403);
        const { data: pa } = await db.from("pin_auth").select("hash").eq("emp_id", e.id).maybeSingle();
        if (pa?.hash) return fail("PIN sudah ditetapkan.", 409);
        // Staff entered before the company was set up wait for the manager.
        const { count: managers } = await db.from("employees").select("id", { count: "exact", head: true })
          .eq("is_admin", true).eq("active", true);
        if (!managers) return fail("Syarikat belum disediakan oleh pengurus.", 409);
        const pin = String(body.pin ?? "");
        const weak = weakPin(pin);
        if (weak) return fail(weak);
        await setPin(e.id, pin);
        return await session(e);
      }

      case "change": {
        const me = await caller(req);
        if (!me) return fail("Sila log masuk semula.", 401);
        const { data: pa } = await db.from("pin_auth").select("*").eq("emp_id", me.id).maybeSingle();
        if (!pa?.hash || (await pinHash(pa.salt, String(body.oldPin ?? ""))) !== pa.hash) return fail("PIN lama salah.", 401);
        const weak = weakPin(String(body.newPin ?? ""));
        if (weak) return fail(weak);
        await setPin(me.id, String(body.newPin));
        return reply({ ok: true });
      }

      case "reset": {
        const me = await caller(req);
        if (!me?.is_admin) return fail("Hanya pengurus boleh set semula PIN.", 403);
        await db.from("pin_auth").upsert({ emp_id: String(body.empId ?? ""), salt: null, hash: null, failed: 0, locked_until: null });
        return reply({ ok: true });
      }

      case "bootstrap": {
        // Staff may be entered in advance; the company exists once it has a manager.
        const { count } = await db.from("employees").select("id", { count: "exact", head: true }).eq("is_admin", true);
        if ((count ?? 0) > 0) return fail("Syarikat sudah wujud. Log masuk sebagai pengurus.", 409);
        // Only someone given the setup code (by the developer) may create the company.
        const code = Deno.env.get("SETUP_CODE") ?? "";
        if (!code || String(body.setupCode ?? "").trim().toUpperCase() !== code.toUpperCase()) {
          return fail("Kod persediaan salah. Dapatkan kod daripada pembangun sistem.", 403);
        }
        const emp = body.employee as Record<string, unknown> | undefined;
        const settings = body.settings as Record<string, unknown> | undefined;
        if (!emp?.id || !emp?.name || emp.isAdmin !== true || !settings) return fail("Maklumat syarikat tidak lengkap.");
        const pin = String(body.pin ?? "");
        const weak = weakPin(pin);
        if (weak) return fail(weak);
        const id = String(emp.id);
        const { error: e1 } = await db.from("employees").insert({
          id, name: String(emp.name), is_admin: true, active: true, branch_id: String(emp.branchId ?? ""), data: emp,
        });
        if (e1) return fail(e1.message, 500);
        await db.from("settings").upsert({ id: 1, data: settings });
        await setPin(id, pin);
        return await session({ id, auth_user_id: null, is_admin: true, active: true });
      }

      default:
        return fail("Tindakan tidak dikenali.");
    }
  } catch (err) {
    return fail(String((err as Error).message ?? err), 500);
  }
});
