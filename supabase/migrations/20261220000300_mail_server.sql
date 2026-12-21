-- RAR SmartDocs — the owner's own mail server (SMTP) for sign-in and invite email.
--
-- * Only platform admins (rows in app_private.platform_admins, added by SQL by
--   whoever runs the project) can read or change the settings.
-- * The SMTP password lives in Supabase Vault, never in a plain column, and is
--   never returned to a browser. Only the service role (the `mail` Edge
--   Function) can read it, through mail_config_for_service().
-- * mail_log rate-limits sending so the sign-in form cannot be used to flood
--   an inbox.

create table app_private.platform_admins (
  user_id  uuid primary key references auth.users (id) on delete cascade,
  added_at timestamptz not null default now()
);

create table app_private.mail_settings (
  id                 smallint primary key default 1 check (id = 1),
  host               text not null check (host ~ '^[A-Za-z0-9.-]{3,253}$'),
  port               integer not null check (port in (465, 2525)),
  username           text not null check (char_length(username) between 1 and 320),
  password_secret_id uuid,
  from_email         text not null check (from_email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  from_name          text not null default 'RAR SmartDocs' check (char_length(btrim(from_name)) between 1 and 80),
  site_url           text not null default 'https://files.freebangla.com' check (site_url ~ '^https://[^/?#]+$'),
  enabled            boolean not null default true,
  updated_at         timestamptz not null default now(),
  updated_by         uuid references auth.users (id) on delete set null
);

create table app_private.mail_log (
  id      bigint generated always as identity primary key,
  kind    text not null check (kind in ('signin', 'invite', 'test')),
  email   text not null,
  ok      boolean not null,
  detail  text,
  sent_at timestamptz not null default now()
);
create index mail_log_email_time_idx on app_private.mail_log (email, sent_at desc);
create index mail_log_time_idx on app_private.mail_log (sent_at desc);

create function app_private.is_platform_admin()
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (select 1 from app_private.platform_admins where user_id = auth.uid())
$$;

-- ---------------------------------------------------------------------------
-- For the app (signed-in people)
-- ---------------------------------------------------------------------------

create function public.is_platform_admin()
returns boolean
language sql stable security definer
set search_path = ''
as $$ select app_private.is_platform_admin() $$;

create function public.get_mail_settings()
returns table (host text, port integer, username text, from_email text, from_name text,
               enabled boolean, has_password boolean, updated_at timestamptz,
               last_ok_at timestamptz, last_error text, last_error_at timestamptz)
language plpgsql stable security definer
set search_path = ''
as $$
begin
  if not app_private.is_platform_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  return query
  select s.host, s.port, s.username, s.from_email, s.from_name, s.enabled,
         s.password_secret_id is not null, s.updated_at,
         (select max(l.sent_at) from app_private.mail_log l where l.ok),
         (select l.detail from app_private.mail_log l where not l.ok order by l.sent_at desc limit 1),
         (select max(l.sent_at) from app_private.mail_log l where not l.ok)
  from app_private.mail_settings s
  where s.id = 1;
end
$$;

-- p_password null or empty keeps the stored password.
create function public.save_mail_settings(
  p_host text, p_port integer, p_username text, p_password text,
  p_from_email text, p_from_name text, p_enabled boolean default true)
returns void
language plpgsql security definer
set search_path = ''
as $$
declare
  v_secret uuid;
begin
  if not app_private.is_platform_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_port not in (465, 2525) then
    raise exception 'port_not_allowed' using errcode = '22023',
      detail = 'Edge Functions cannot reach ports 25 and 587; use 465 (SSL) or 2525';
  end if;

  select password_secret_id into v_secret from app_private.mail_settings where id = 1;
  if coalesce(p_password, '') <> '' then
    if v_secret is null then
      v_secret := vault.create_secret(p_password, 'smartdocs_smtp_password_' || gen_random_uuid(),
                                      'SMTP password for RAR SmartDocs mail');
    else
      perform vault.update_secret(v_secret, p_password);
    end if;
  elsif v_secret is null then
    raise exception 'password_required' using errcode = '22023';
  end if;

  insert into app_private.mail_settings (id, host, port, username, password_secret_id, from_email, from_name, enabled, updated_at, updated_by)
  values (1, lower(btrim(p_host)), p_port, btrim(p_username), v_secret, lower(btrim(p_from_email)),
          coalesce(nullif(btrim(p_from_name), ''), 'RAR SmartDocs'), coalesce(p_enabled, true), now(), auth.uid())
  on conflict (id) do update
    set host = excluded.host, port = excluded.port, username = excluded.username,
        password_secret_id = excluded.password_secret_id, from_email = excluded.from_email,
        from_name = excluded.from_name, enabled = excluded.enabled,
        updated_at = now(), updated_by = auth.uid();
end
$$;

revoke all on function public.is_platform_admin(), public.get_mail_settings(),
  public.save_mail_settings(text, integer, text, text, text, text, boolean) from public, anon;
grant execute on function public.is_platform_admin(), public.get_mail_settings(),
  public.save_mail_settings(text, integer, text, text, text, text, boolean) to authenticated;

-- ---------------------------------------------------------------------------
-- For the `mail` Edge Function only (service role)
-- ---------------------------------------------------------------------------

create function public.mail_config_for_service()
returns table (host text, port integer, username text, password text,
               from_email text, from_name text, site_url text)
language sql stable security definer
set search_path = ''
as $$
  select s.host, s.port, s.username, d.decrypted_secret, s.from_email, s.from_name, s.site_url
  from app_private.mail_settings s
  join vault.decrypted_secrets d on d.id = s.password_secret_id
  where s.id = 1 and s.enabled
$$;

-- 'ok', or why sending to this address must wait.
create function public.mail_rate_check(p_email text)
returns text
language sql stable security definer
set search_path = ''
as $$
  select case
    when exists (select 1 from app_private.mail_log
                 where email = lower(p_email) and sent_at > now() - interval '60 seconds') then 'too_soon'
    when (select count(*) from app_private.mail_log
          where email = lower(p_email) and sent_at > now() - interval '1 hour') >= 6 then 'too_many'
    when (select count(*) from app_private.mail_log
          where sent_at > now() - interval '1 hour') >= 300 then 'busy'
    else 'ok'
  end
$$;

create function public.mail_log_add(p_kind text, p_email text, p_ok boolean, p_detail text default null)
returns void
language sql security definer
set search_path = ''
as $$
  insert into app_private.mail_log (kind, email, ok, detail)
  values (p_kind, lower(p_email), p_ok, left(p_detail, 300))
$$;

-- The pending invitation behind a raw token, if p_user may manage it.
create function public.invitation_for_mail(p_token text, p_user uuid)
returns table (email text, role text, workspace_name text, inviter_email text)
language sql stable security definer
set search_path = ''
as $$
  select i.email_normalized, i.role, w.name, u.email::text
  from public.invitations i
  join public.workspaces w on w.id = i.workspace_id and w.status = 'active'
  join public.workspace_members m on m.workspace_id = i.workspace_id and m.user_id = p_user
                                  and m.status = 'active' and m.role in ('owner', 'admin')
  join auth.users u on u.id = p_user
  where i.token_hash = sha256(convert_to(coalesce(p_token, ''), 'UTF8'))
    and i.status = 'pending' and i.expires_at > now()
$$;

create function public.is_platform_admin_user(p_user uuid)
returns boolean
language sql stable security definer
set search_path = ''
as $$ select exists (select 1 from app_private.platform_admins where user_id = p_user) $$;

revoke all on function public.mail_config_for_service(), public.mail_rate_check(text),
  public.mail_log_add(text, text, boolean, text), public.invitation_for_mail(text, uuid),
  public.is_platform_admin_user(uuid)
  from public, anon, authenticated;
grant execute on function public.mail_config_for_service(), public.mail_rate_check(text),
  public.mail_log_add(text, text, boolean, text), public.invitation_for_mail(text, uuid),
  public.is_platform_admin_user(uuid)
  to service_role;

revoke all on all tables in schema app_private from public, anon, authenticated;
revoke all on all functions in schema app_private from public, anon;
grant execute on function app_private.member_role(uuid), app_private.has_role(uuid, text[]),
  app_private.is_platform_admin() to authenticated;
