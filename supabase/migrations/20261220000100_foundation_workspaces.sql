-- RAR SmartDocs — Phase 01 foundation (S300/S310)
-- Workspaces, members, invitations, seat limits, roles, audit, RLS.
--
-- Rules enforced here (see docs/MASTER_DEVELOPMENT_BLUEPRINT.md §1.1, §5, §6):
--   * personal workspace: max 3 active members, company: max 10, owner included
--   * seat limit is enforced by a trigger that locks the workspace row, so
--     concurrent invitation accepts cannot exceed the limit
--   * clients get read-only table access through RLS; every write goes through
--     SECURITY DEFINER functions that check auth.uid() and role
--   * no raw invitation tokens are stored (sha256 only)

create schema if not exists app_private;
revoke all on schema app_private from public;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.workspaces (
  id          uuid primary key default gen_random_uuid(),
  kind        text not null check (kind in ('personal', 'company')),
  name        text not null check (char_length(btrim(name)) between 1 and 120),
  owner_id    uuid not null references auth.users (id) on delete restrict,
  seat_limit  smallint generated always as
                (case kind when 'personal' then 3 else 10 end) stored,
  status      text not null default 'active' check (status in ('active', 'archived')),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create table public.workspace_members (
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  user_id      uuid not null references auth.users (id) on delete cascade,
  role         text not null check (role in ('owner', 'admin', 'uploader', 'viewer')),
  status       text not null default 'active' check (status in ('active', 'suspended', 'removed')),
  joined_at    timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  primary key (workspace_id, user_id)
);

create unique index workspace_members_one_active_owner
  on public.workspace_members (workspace_id)
  where role = 'owner' and status = 'active';

create index workspace_members_user_idx
  on public.workspace_members (user_id) where status = 'active';

create table public.invitations (
  id                uuid primary key default gen_random_uuid(),
  workspace_id      uuid not null references public.workspaces (id) on delete cascade,
  email_normalized  text not null
                      check (email_normalized = lower(btrim(email_normalized))
                             and email_normalized ~ '^[^@\s]+@[^@\s]+$'),
  role              text not null check (role in ('admin', 'uploader', 'viewer')),
  token_hash        bytea not null unique,
  invited_by        uuid not null references auth.users (id),
  status            text not null default 'pending'
                      check (status in ('pending', 'accepted', 'revoked', 'expired')),
  expires_at        timestamptz not null default (now() + interval '7 days'),
  accepted_by       uuid references auth.users (id),
  accepted_at       timestamptz,
  created_at        timestamptz not null default now()
);

create unique index invitations_one_pending_per_email
  on public.invitations (workspace_id, email_normalized)
  where status = 'pending';

create table public.audit_events (
  id             bigint generated always as identity primary key,
  workspace_id   uuid not null references public.workspaces (id) on delete cascade,
  actor_user_id  uuid references auth.users (id) on delete set null,
  action         text not null,
  resource_type  text not null,
  resource_id    text,
  detail         jsonb not null default '{}'::jsonb,
  occurred_at    timestamptz not null default now()
);

create index audit_events_workspace_time_idx
  on public.audit_events (workspace_id, occurred_at desc);

-- ---------------------------------------------------------------------------
-- Private helpers (schema not exposed through the API)
-- ---------------------------------------------------------------------------

create function app_private.member_role(p_workspace_id uuid)
returns text
language sql stable security definer
set search_path = ''
as $$
  select m.role
  from public.workspace_members m
  join public.workspaces w on w.id = m.workspace_id
  where m.workspace_id = p_workspace_id
    and m.user_id = auth.uid()
    and m.status = 'active'
    and w.status = 'active'
$$;

create function app_private.has_role(p_workspace_id uuid, p_roles text[])
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select coalesce(app_private.member_role(p_workspace_id) = any (p_roles), false)
$$;

create function app_private.audit(
  p_workspace_id uuid, p_action text, p_resource_type text,
  p_resource_id text, p_detail jsonb default '{}'::jsonb)
returns void
language sql security definer
set search_path = ''
as $$
  insert into public.audit_events (workspace_id, actor_user_id, action, resource_type, resource_id, detail)
  values (p_workspace_id, auth.uid(), p_action, p_resource_type, p_resource_id, coalesce(p_detail, '{}'::jsonb))
$$;

-- Seat limit guard: runs for every insert/update that makes a membership active.
create function app_private.enforce_seat_limit()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
declare
  v_limit  smallint;
  v_active integer;
begin
  if new.status <> 'active' then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.status = 'active' then
    return new; -- role change on an already active member
  end if;

  -- Lock the workspace row so concurrent accepts are serialized.
  select seat_limit into v_limit
  from public.workspaces where id = new.workspace_id
  for update;

  select count(*) into v_active
  from public.workspace_members
  where workspace_id = new.workspace_id and status = 'active'
    and user_id <> new.user_id;

  if v_active >= v_limit then
    raise exception 'seat_limit_reached' using errcode = 'P0001',
      detail = format('workspace allows %s active members', v_limit);
  end if;
  return new;
end
$$;

create trigger workspace_members_seat_limit
  before insert or update of status on public.workspace_members
  for each row execute function app_private.enforce_seat_limit();

create function app_private.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end
$$;

create trigger workspaces_touch before update on public.workspaces
  for each row execute function app_private.touch_updated_at();
create trigger workspace_members_touch before update on public.workspace_members
  for each row execute function app_private.touch_updated_at();

-- ---------------------------------------------------------------------------
-- Row level security: read-only for members, no direct writes
-- ---------------------------------------------------------------------------

alter table public.workspaces        enable row level security;
alter table public.workspace_members enable row level security;
alter table public.invitations       enable row level security;
alter table public.audit_events      enable row level security;

revoke all on public.workspaces, public.workspace_members, public.invitations, public.audit_events
  from public, anon, authenticated;
grant select on public.workspaces, public.workspace_members, public.invitations, public.audit_events
  to authenticated;

create policy workspaces_select_members on public.workspaces
  for select to authenticated
  using (app_private.member_role(id) is not null);

create policy members_select_same_workspace on public.workspace_members
  for select to authenticated
  using (app_private.member_role(workspace_id) is not null);

create policy invitations_select_managers on public.invitations
  for select to authenticated
  using (app_private.has_role(workspace_id, array['owner', 'admin']));

create policy audit_select_scoped on public.audit_events
  for select to authenticated
  using (
    app_private.has_role(workspace_id, array['owner', 'admin'])
    or (actor_user_id = auth.uid() and app_private.has_role(workspace_id, array['uploader']))
  );

-- ---------------------------------------------------------------------------
-- API functions (exposed as RPC)
-- ---------------------------------------------------------------------------

create function public.create_workspace(p_kind text, p_name text)
returns uuid
language plpgsql security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_id   uuid;
begin
  if v_user is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  insert into public.workspaces (kind, name, owner_id)
  values (p_kind, btrim(p_name), v_user)
  returning id into v_id;
  insert into public.workspace_members (workspace_id, user_id, role)
  values (v_id, v_user, 'owner');
  perform app_private.audit(v_id, 'workspace.create', 'workspace', v_id::text,
                            jsonb_build_object('kind', p_kind));
  return v_id;
end
$$;

-- Returns the raw token once; only its sha256 is stored.
create function public.create_invitation(p_workspace_id uuid, p_email text, p_role text)
returns text
language plpgsql security definer
set search_path = ''
as $$
declare
  v_my_role text := app_private.member_role(p_workspace_id);
  v_email   text := lower(btrim(p_email));
  v_token   text;
  v_limit   smallint;
  v_active  integer;
  v_id      uuid;
begin
  if auth.uid() is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if v_my_role is null or v_my_role not in ('owner', 'admin') then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_role not in ('admin', 'uploader', 'viewer') then
    raise exception 'invalid_role' using errcode = '22023';
  end if;
  if v_my_role = 'admin' and p_role = 'admin' then
    raise exception 'forbidden' using errcode = '42501',
      detail = 'admins can invite uploaders and viewers only';
  end if;

  select seat_limit into v_limit from public.workspaces where id = p_workspace_id;
  select count(*) into v_active from public.workspace_members
  where workspace_id = p_workspace_id and status = 'active';
  if v_active >= v_limit then
    raise exception 'seat_limit_reached' using errcode = 'P0001';
  end if;

  -- An older pending invite for the same address is replaced.
  update public.invitations set status = 'revoked'
  where workspace_id = p_workspace_id and email_normalized = v_email and status = 'pending';

  v_token := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
  insert into public.invitations (workspace_id, email_normalized, role, token_hash, invited_by)
  values (p_workspace_id, v_email, p_role, sha256(convert_to(v_token, 'UTF8')), auth.uid())
  returning id into v_id;

  perform app_private.audit(p_workspace_id, 'invitation.create', 'invitation', v_id::text,
                            jsonb_build_object('role', p_role));
  return v_token;
end
$$;

create function public.accept_invitation(p_token text)
returns uuid
language plpgsql security definer
set search_path = ''
as $$
declare
  v_user  uuid := auth.uid();
  v_email text;
  v_inv   public.invitations%rowtype;
begin
  if v_user is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select * into v_inv from public.invitations
  where token_hash = sha256(convert_to(coalesce(p_token, ''), 'UTF8'))
  for update;

  if not found or v_inv.status <> 'pending' then
    raise exception 'invitation_invalid' using errcode = 'P0002';
  end if;
  if v_inv.expires_at <= now() then
    update public.invitations set status = 'expired' where id = v_inv.id;
    raise exception 'invitation_expired' using errcode = 'P0002';
  end if;

  select lower(btrim(u.email)) into v_email from auth.users u where u.id = v_user;
  if v_email is distinct from v_inv.email_normalized then
    raise exception 'invitation_email_mismatch' using errcode = '42501';
  end if;

  -- Seat limit trigger fires here and locks the workspace row.
  insert into public.workspace_members (workspace_id, user_id, role, status)
  values (v_inv.workspace_id, v_user, v_inv.role, 'active')
  on conflict (workspace_id, user_id) do update
    set role = excluded.role, status = 'active'
    where public.workspace_members.status <> 'active'
      and public.workspace_members.role <> 'owner';

  if not found then
    raise exception 'already_member' using errcode = '23505';
  end if;

  update public.invitations
  set status = 'accepted', accepted_by = v_user, accepted_at = now()
  where id = v_inv.id;

  perform app_private.audit(v_inv.workspace_id, 'member.join', 'member', v_user::text,
                            jsonb_build_object('role', v_inv.role));
  return v_inv.workspace_id;
end
$$;

create function public.revoke_invitation(p_invitation_id uuid)
returns void
language plpgsql security definer
set search_path = ''
as $$
declare
  v_ws uuid;
begin
  select workspace_id into v_ws from public.invitations
  where id = p_invitation_id and status = 'pending';
  if v_ws is null or not app_private.has_role(v_ws, array['owner', 'admin']) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  update public.invitations set status = 'revoked' where id = p_invitation_id;
  perform app_private.audit(v_ws, 'invitation.revoke', 'invitation', p_invitation_id::text);
end
$$;

create function public.change_member_role(p_workspace_id uuid, p_user_id uuid, p_role text)
returns void
language plpgsql security definer
set search_path = ''
as $$
declare
  v_my_role     text := app_private.member_role(p_workspace_id);
  v_target_role text;
begin
  if p_role not in ('admin', 'uploader', 'viewer') then
    raise exception 'invalid_role' using errcode = '22023';
  end if;
  select role into v_target_role from public.workspace_members
  where workspace_id = p_workspace_id and user_id = p_user_id and status = 'active';
  if v_target_role is null or v_target_role = 'owner' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if not (v_my_role = 'owner'
          or (v_my_role = 'admin' and v_target_role <> 'admin' and p_role <> 'admin')) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  update public.workspace_members set role = p_role
  where workspace_id = p_workspace_id and user_id = p_user_id;
  perform app_private.audit(p_workspace_id, 'member.role_change', 'member', p_user_id::text,
                            jsonb_build_object('from', v_target_role, 'to', p_role));
end
$$;

create function public.remove_member(p_workspace_id uuid, p_user_id uuid)
returns void
language plpgsql security definer
set search_path = ''
as $$
declare
  v_my_role     text := app_private.member_role(p_workspace_id);
  v_target_role text;
begin
  select role into v_target_role from public.workspace_members
  where workspace_id = p_workspace_id and user_id = p_user_id and status = 'active';
  if v_target_role is null or v_target_role = 'owner' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if not (v_my_role = 'owner'
          or (v_my_role = 'admin' and v_target_role in ('uploader', 'viewer'))
          or p_user_id = auth.uid()) then  -- any non-owner may leave
    raise exception 'forbidden' using errcode = '42501';
  end if;
  update public.workspace_members set status = 'removed'
  where workspace_id = p_workspace_id and user_id = p_user_id;
  perform app_private.audit(p_workspace_id, 'member.remove', 'member', p_user_id::text);
end
$$;

revoke all on function
  public.create_workspace(text, text),
  public.create_invitation(uuid, text, text),
  public.accept_invitation(text),
  public.revoke_invitation(uuid),
  public.change_member_role(uuid, uuid, text),
  public.remove_member(uuid, uuid)
  from public, anon;
grant execute on function
  public.create_workspace(text, text),
  public.create_invitation(uuid, text, text),
  public.accept_invitation(text),
  public.revoke_invitation(uuid),
  public.change_member_role(uuid, uuid, text),
  public.remove_member(uuid, uuid)
  to authenticated;

revoke all on all functions in schema app_private from public, anon;
grant usage on schema app_private to authenticated;
grant execute on function
  app_private.member_role(uuid),
  app_private.has_role(uuid, text[])
  to authenticated;
