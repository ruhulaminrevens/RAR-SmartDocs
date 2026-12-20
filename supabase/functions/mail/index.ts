// RAR SmartDocs — sends sign-in, invite and test email through the owner's
// own mail server (SMTP), set in the app's Setup screen.
//
// POST { kind: "signin", email }            no sign-in needed; rate limited
// POST { kind: "invite", token }            caller must manage that invitation
// POST { kind: "test" }                     caller must be a platform admin
//
// The SMTP password is read with the service role from Vault and never leaves
// this function. Edge Functions cannot reach ports 25 or 587, so the database
// only accepts 465 (SSL) or 2525.
//
// Deployed with verify_jwt = false because sign-in mail is sent before the
// person has a session; "invite" and "test" check the caller's token here.

import { createClient } from "npm:@supabase/supabase-js@2";
import nodemailer from "npm:nodemailer@6";

const SITE = (Deno.env.get("SMARTDOCS_SITE_URL") ?? "https://files.freebangla.com").replace(/\/+$/, "");
const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false, autoRefreshToken: false },
});

const EMAIL = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

type Config = {
  host: string;
  port: number;
  username: string;
  password: string;
  from_email: string;
  from_name: string;
  site_url: string;
};

function corsHeaders(origin: string | null): Record<string, string> {
  const allowed = origin && (origin === SITE || /^http:\/\/localhost:\d+$/.test(origin)) ? origin : SITE;
  return {
    "Access-Control-Allow-Origin": allowed,
    "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
}

function reply(origin: string | null, status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders(origin), "Content-Type": "application/json" },
  });
}

function esc(s: string) {
  return s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]!));
}

async function config(): Promise<Config | null> {
  const { data, error } = await admin.rpc("mail_config_for_service");
  if (error) throw new Error(`config: ${error.message}`);
  const row = (data as Config[] | null)?.[0];
  return row && row.password ? row : null;
}

async function caller(req: Request) {
  const auth = req.headers.get("Authorization") ?? "";
  const jwt = auth.startsWith("Bearer ") ? auth.slice(7) : "";
  if (!jwt || jwt.split(".").length !== 3) return null;
  const { data, error } = await admin.auth.getUser(jwt);
  return error ? null : data.user;
}

async function log(kind: string, email: string, ok: boolean, detail?: string) {
  await admin.rpc("mail_log_add", { p_kind: kind, p_email: email, p_ok: ok, p_detail: detail ?? null });
}

async function rateOk(email: string) {
  const { data, error } = await admin.rpc("mail_rate_check", { p_email: email });
  if (error) throw new Error(`rate: ${error.message}`);
  return data as string;
}

function layout(title: string, lines: string[], button?: { href: string; label: string }) {
  const body = lines.map((l) => `<p style="margin:0 0 12px">${l}</p>`).join("");
  const btn = button
    ? `<p style="margin:20px 0"><a href="${esc(button.href)}" style="background:#6D35FF;color:#fff;padding:12px 20px;border-radius:10px;text-decoration:none;font-weight:600">${esc(button.label)}</a></p>
       <p style="margin:0 0 12px;font-size:12px;color:#667">Button কাজ না করলে এই link খুলুন:<br><span style="word-break:break-all">${esc(button.href)}</span></p>`
    : "";
  return `<!doctype html><html><body style="margin:0;background:#F4F6FB;font-family:system-ui,'Noto Sans Bengali',sans-serif;color:#141A2A">
<div style="max-width:520px;margin:24px auto;background:#fff;border-radius:14px;padding:28px">
<p style="margin:0 0 18px;font-weight:700;color:#6D35FF">RAR SmartDocs</p>
<h2 style="margin:0 0 16px;font-size:20px">${esc(title)}</h2>${body}${btn}
</div></body></html>`;
}

async function send(cfg: Config, to: string, subject: string, text: string, html: string) {
  const transport = nodemailer.createTransport({
    host: cfg.host,
    port: cfg.port,
    secure: cfg.port === 465,
    auth: { user: cfg.username, pass: cfg.password },
    connectionTimeout: 10_000,
    greetingTimeout: 10_000,
    socketTimeout: 20_000,
  });
  const fromName = cfg.from_name.replace(/["<>\r\n]/g, "").trim() || "RAR SmartDocs";
  await transport.sendMail({ from: `"${fromName}" <${cfg.from_email}>`, to, subject, text, html });
}

async function signinLink(email: string, site: string) {
  let res = await admin.auth.admin.generateLink({ type: "magiclink", email });
  if (res.error) {
    // A first-time address has no account yet; an invite link creates and confirms it.
    res = await admin.auth.admin.generateLink({ type: "invite", email });
  }
  if (res.error || !res.data?.properties?.hashed_token) {
    throw new Error(`link: ${res.error?.message ?? "no token"}`);
  }
  const p = res.data.properties;
  const url = new URL(site + "/");
  url.searchParams.set("signin", p.hashed_token);
  url.searchParams.set("type", p.verification_type);
  return url.toString();
}

Deno.serve(async (req) => {
  const origin = req.headers.get("Origin");
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders(origin) });
  if (req.method !== "POST") return reply(origin, 405, { code: "method_not_allowed" });

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return reply(origin, 400, { code: "bad_request" });
  }
  const kind = String(body.kind ?? "");

  try {
    const cfg = await config();
    if (!cfg) return reply(origin, 409, { code: "not_configured" });
    const site = cfg.site_url.replace(/\/+$/, "");

    if (kind === "signin") {
      const email = String(body.email ?? "").trim().toLowerCase();
      if (!EMAIL.test(email) || email.length > 320) return reply(origin, 400, { code: "bad_email" });
      const rate = await rateOk(email);
      if (rate !== "ok") return reply(origin, 429, { code: rate });
      const link = await signinLink(email, site);
      try {
        await send(
          cfg,
          email,
          "RAR SmartDocs-এ sign in করুন",
          `RAR SmartDocs-এ sign in করতে এই link খুলুন (একবারই কাজ করবে):\n${link}\n\nআপনি না চাইলে এই email উপেক্ষা করুন।`,
          layout("Sign in করুন", [
            "RAR SmartDocs-এ sign in করতে নিচের button-এ চাপ দিন। যে browser-এ link চেয়েছেন সেটাতেই খুলুন।",
            "Link একবারই কাজ করবে, আর কিছুক্ষণ পরে মেয়াদ শেষ হবে।",
            "আপনি না চাইলে এই email উপেক্ষা করুন।",
          ], { href: link, label: "Sign in" }),
        );
        await log("signin", email, true);
      } catch (e) {
        await log("signin", email, false, String((e as Error).message));
        return reply(origin, 502, { code: "smtp_failed" });
      }
      return reply(origin, 200, { sent: true });
    }

    const user = await caller(req);
    if (!user) return reply(origin, 401, { code: "not_authenticated" });

    if (kind === "invite") {
      const token = String(body.token ?? "");
      if (token.length < 32 || token.length > 128) return reply(origin, 400, { code: "bad_token" });
      const { data, error } = await admin.rpc("invitation_for_mail", { p_token: token, p_user: user.id });
      if (error) throw new Error(`invite: ${error.message}`);
      const inv = (data as { email: string; role: string; workspace_name: string; inviter_email: string }[])?.[0];
      if (!inv) return reply(origin, 403, { code: "forbidden" });
      const rate = await rateOk(inv.email);
      if (rate !== "ok") return reply(origin, 429, { code: rate });
      const link = `${site}/?invite=${encodeURIComponent(token)}`;
      const role = { admin: "Admin", uploader: "Uploader", viewer: "Viewer" }[inv.role] ?? inv.role;
      try {
        await send(
          cfg,
          inv.email,
          `"${inv.workspace_name}" workspace-এ RAR SmartDocs-এ যোগ দিন`,
          `${inv.inviter_email} আপনাকে "${inv.workspace_name}" workspace-এ ${role} হিসেবে ডেকেছেন।\nএই link খুলে ${inv.email} দিয়ে sign in করুন (৭ দিন কাজ করবে):\n${link}`,
          layout(`"${inv.workspace_name}"-এ যোগ দিন`, [
            `${esc(inv.inviter_email)} আপনাকে <b>${esc(inv.workspace_name)}</b> workspace-এ <b>${esc(role)}</b> হিসেবে ডেকেছেন।`,
            `Link খুলে <b>${esc(inv.email)}</b> দিয়ে sign in করুন। Link ৭ দিন কাজ করবে।`,
          ], { href: link, label: "Invite খুলুন" }),
        );
        await log("invite", inv.email, true);
      } catch (e) {
        await log("invite", inv.email, false, String((e as Error).message));
        return reply(origin, 502, { code: "smtp_failed" });
      }
      return reply(origin, 200, { sent: true, to: inv.email });
    }

    if (kind === "test") {
      const { data: isAdmin, error } = await admin.rpc("is_platform_admin_user", { p_user: user.id });
      if (error) throw new Error(`admin: ${error.message}`);
      if (!isAdmin) return reply(origin, 403, { code: "forbidden" });
      const to = (user.email ?? "").toLowerCase();
      if (!EMAIL.test(to)) return reply(origin, 400, { code: "bad_email" });
      try {
        await send(
          cfg,
          to,
          "RAR SmartDocs: email server কাজ করছে",
          "এই email এসেছে মানে RAR SmartDocs আপনার email server দিয়ে পাঠাতে পারছে।",
          layout("Email server কাজ করছে", [
            "এই email এসেছে মানে RAR SmartDocs আপনার নিজের email server দিয়ে sign-in আর invite-এর email পাঠাতে পারছে।",
          ]),
        );
        await log("test", to, true);
      } catch (e) {
        const detail = String((e as Error).message);
        await log("test", to, false, detail);
        return reply(origin, 502, { code: "smtp_failed", detail: detail.slice(0, 200) });
      }
      return reply(origin, 200, { sent: true, to });
    }

    return reply(origin, 400, { code: "unknown_kind" });
  } catch (e) {
    console.error(String((e as Error).message));
    return reply(origin, 500, { code: "server_error" });
  }
});
