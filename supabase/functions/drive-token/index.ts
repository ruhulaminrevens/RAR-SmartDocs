// RAR SmartDocs — keeps Google Drive connected (ADR 0015).
//
// POST { action: "link", code }   exchange a one-time Google code (GIS code
//                                 client, popup) and keep the refresh token
// POST { action: "token" }        a fresh hour-long Drive token
// POST { action: "unlink" }       revoke at Google and forget the link
//
// Every call needs the person's Supabase session (Authorization header); the
// link belongs to that user. The refresh token stays in Supabase Vault and is
// read only here with the service role; the browser only ever receives
// short-lived access tokens. Scope is drive.file: only files this app made.
//
// Needs the Edge Function secret GOOGLE_CLIENT_SECRET of the OAuth "Web
// application" client the app already uses; the owner enters it in Supabase.

import { createClient } from "npm:@supabase/supabase-js@2";

const SITE = (Deno.env.get("SMARTDOCS_SITE_URL") ?? "https://files.freebangla.com").replace(/\/+$/, "");
// The app's public OAuth Client ID (also in apps/smartdocs_flutter/config/public.json).
const CLIENT_ID = Deno.env.get("GOOGLE_CLIENT_ID") ?? "873943507608-g6645c8gc1k8iioolgd62ukduhffo859.apps.googleusercontent.com";
const CLIENT_SECRET = Deno.env.get("GOOGLE_CLIENT_SECRET") ?? "";
const SCOPE = "https://www.googleapis.com/auth/drive.file";
const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false, autoRefreshToken: false },
});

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
    headers: { ...corsHeaders(origin), "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}

async function google(params: Record<string, string>) {
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ client_id: CLIENT_ID, client_secret: CLIENT_SECRET, ...params }),
  });
  const body = await res.json().catch(() => ({}));
  return { ok: res.ok, body: body as Record<string, unknown> };
}

// The id_token is only read for the account's email, to show which Google
// account is linked; it came straight from Google over TLS just now.
function emailFromIdToken(idToken: unknown): string {
  if (typeof idToken !== "string") return "";
  try {
    const part = idToken.split(".")[1].replace(/-/g, "+").replace(/_/g, "/");
    const json = JSON.parse(atob(part + "=".repeat((4 - (part.length % 4)) % 4)));
    return typeof json.email === "string" ? json.email : "";
  } catch {
    return "";
  }
}

Deno.serve(async (req) => {
  const origin = req.headers.get("origin");
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders(origin) });
  if (req.method !== "POST") return reply(origin, 405, { error: "method" });
  if (!CLIENT_ID || !CLIENT_SECRET) return reply(origin, 503, { error: "not_configured" });

  const jwt = (req.headers.get("authorization") ?? "").replace(/^Bearer\s+/i, "");
  const { data: who, error: whoError } = await admin.auth.getUser(jwt);
  const user = who?.user;
  if (whoError || !user) return reply(origin, 401, { error: "sign_in" });

  let input: Record<string, unknown> = {};
  try {
    input = await req.json();
  } catch {
    return reply(origin, 400, { error: "json" });
  }

  try {
    if (input.action === "link") {
      const code = typeof input.code === "string" ? input.code : "";
      if (!code || code.length > 2048) return reply(origin, 400, { error: "code" });
      const r = await google({ code, grant_type: "authorization_code", redirect_uri: "postmessage" });
      if (!r.ok) return reply(origin, 400, { error: "google", detail: String(r.body.error ?? "exchange failed") });
      const scopes = String(r.body.scope ?? "").split(" ");
      if (!scopes.includes(SCOPE)) return reply(origin, 400, { error: "scope" });
      const refresh = typeof r.body.refresh_token === "string" ? r.body.refresh_token : "";
      if (!refresh) return reply(origin, 409, { error: "no_refresh_token" });
      const email = emailFromIdToken(r.body.id_token);
      const { error } = await admin.rpc("drive_link_save", { p_user: user.id, p_refresh: refresh, p_email: email });
      if (error) throw new Error(error.message);
      return reply(origin, 200, {
        access_token: r.body.access_token,
        expires_in: r.body.expires_in ?? 3600,
        email,
      });
    }

    if (input.action === "token") {
      const { data: refresh, error } = await admin.rpc("drive_link_token", { p_user: user.id });
      if (error) throw new Error(error.message);
      if (!refresh) return reply(origin, 404, { error: "not_linked" });
      const r = await google({ refresh_token: String(refresh), grant_type: "refresh_token" });
      if (!r.ok) {
        // Revoked at Google, or the app's consent was removed: forget it.
        if (r.body.error === "invalid_grant") await admin.rpc("drive_link_delete", { p_user: user.id });
        return reply(origin, 401, { error: "relink", detail: String(r.body.error ?? "refresh failed") });
      }
      if (typeof r.body.refresh_token === "string") {
        await admin.rpc("drive_link_save", { p_user: user.id, p_refresh: r.body.refresh_token, p_email: "" });
      }
      return reply(origin, 200, { access_token: r.body.access_token, expires_in: r.body.expires_in ?? 3600 });
    }

    if (input.action === "unlink") {
      const { data: refresh } = await admin.rpc("drive_link_token", { p_user: user.id });
      if (refresh) {
        await fetch("https://oauth2.googleapis.com/revoke", {
          method: "POST",
          headers: { "Content-Type": "application/x-www-form-urlencoded" },
          body: new URLSearchParams({ token: String(refresh) }),
        }).catch(() => undefined);
      }
      const { error } = await admin.rpc("drive_link_delete", { p_user: user.id });
      if (error) throw new Error(error.message);
      return reply(origin, 200, { ok: true });
    }

    return reply(origin, 400, { error: "action" });
  } catch (e) {
    console.error("drive-token", (e as Error).message);
    return reply(origin, 500, { error: "server" });
  }
});
