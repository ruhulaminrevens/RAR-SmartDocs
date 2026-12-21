-- Google Drive that stays connected (ADR 0015).
--
-- A browser-only Google token lasts about an hour, so the app used to ask the
-- person to connect Drive again and again. Instead, the person links Drive
-- once; Google gives a refresh token, which is kept here in Supabase Vault
-- (encrypted) and used only by the `drive-token` Edge Function to fetch a
-- fresh hour-long token whenever the app asks. The refresh token never goes
-- to the browser. Scope stays drive.file: only files this app made.

create table app_private.drive_links (
  user_id      uuid primary key references auth.users (id) on delete cascade,
  google_email text,
  secret_id    uuid not null,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
alter table app_private.drive_links enable row level security;
revoke all on app_private.drive_links from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- For the person: is my Drive linked, and with which Google account?
-- ---------------------------------------------------------------------------
create function public.drive_link_status()
returns table (linked boolean, google_email text, linked_at timestamptz)
language sql stable security definer
set search_path = ''
as $$
  select true, l.google_email, l.updated_at
  from app_private.drive_links l
  where l.user_id = auth.uid()
$$;

revoke all on function public.drive_link_status() from public, anon;
grant execute on function public.drive_link_status() to authenticated;

-- ---------------------------------------------------------------------------
-- For the `drive-token` Edge Function only (service role)
-- ---------------------------------------------------------------------------
create function public.drive_link_save(p_user uuid, p_refresh text, p_email text)
returns void
language plpgsql security definer
set search_path = ''
as $$
declare
  v_secret uuid;
begin
  if p_user is null or coalesce(p_refresh, '') = '' then
    raise exception 'user and refresh token are required';
  end if;
  select secret_id into v_secret from app_private.drive_links where user_id = p_user;
  if v_secret is null then
    v_secret := vault.create_secret(p_refresh, 'smartdocs_drive_refresh_' || p_user::text,
                                    'RAR SmartDocs Google Drive refresh token');
    insert into app_private.drive_links (user_id, google_email, secret_id)
    values (p_user, nullif(p_email, ''), v_secret);
  else
    perform vault.update_secret(v_secret, p_refresh);
    update app_private.drive_links
    set google_email = coalesce(nullif(p_email, ''), google_email), updated_at = now()
    where user_id = p_user;
  end if;
end
$$;

create function public.drive_link_token(p_user uuid)
returns text
language sql stable security definer
set search_path = ''
as $$
  select d.decrypted_secret
  from app_private.drive_links l
  join vault.decrypted_secrets d on d.id = l.secret_id
  where l.user_id = p_user
$$;

create function public.drive_link_delete(p_user uuid)
returns void
language plpgsql security definer
set search_path = ''
as $$
declare
  v_secret uuid;
begin
  delete from app_private.drive_links where user_id = p_user returning secret_id into v_secret;
  if v_secret is not null then
    delete from vault.secrets where id = v_secret;
  end if;
end
$$;

revoke all on function public.drive_link_save(uuid, text, text), public.drive_link_token(uuid),
  public.drive_link_delete(uuid) from public, anon, authenticated;
grant execute on function public.drive_link_save(uuid, text, text), public.drive_link_token(uuid),
  public.drive_link_delete(uuid) to service_role;
