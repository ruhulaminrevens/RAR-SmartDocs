-- RAR SmartDocs — team documents (S320, first slice).
-- The list of a workspace's documents, so every member sees the same vault
-- on every device. File bytes are NOT stored here: originals stay on the
-- device that added them and in the uploader's own Google Drive.
--
--   * members read through RLS; every write goes through the functions below
--   * owner/admin: everything; uploader: add, review and edit, trash or delete
--     only what they added; viewer: read only
--   * one row per file per workspace (sha256), so the same file added on two
--     devices is one document

create table public.documents (
  id             uuid primary key default gen_random_uuid(),
  workspace_id   uuid not null references public.workspaces (id) on delete cascade,
  sha256         text not null check (sha256 ~ '^[0-9a-f]{64}$'),
  original_name  text not null check (char_length(original_name) between 1 and 255),
  file_name      text not null check (char_length(file_name) between 1 and 255),
  mime           text not null default '' check (char_length(mime) <= 100),
  size_bytes     bigint not null default 0 check (size_bytes between 0 and 209715200),
  category_code  text not null check (category_code ~ '^[a-z0-9][a-z0-9-]{0,63}$'),
  year           text check (char_length(year) <= 12),
  expires_on     date,
  status         text not null default 'waiting' check (status in ('waiting', 'filed', 'rejected')),
  confidence     smallint not null default 0 check (confidence between 0 and 100),
  source         text not null default 'upload' check (source in ('upload', 'pc', 'whatsapp', 'phoneCamera')),
  ocr_text       text not null default '' check (char_length(ocr_text) <= 4000),
  drive_file_id  text check (drive_file_id ~ '^[A-Za-z0-9_-]{10,200}$'),
  drive_link     text check (drive_link ~ '^https://(drive|docs)\.google\.com/'),
  drive_verified boolean not null default false,
  added_by       uuid references auth.users (id) on delete set null,
  added_at       timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  trashed_at     timestamptz,
  unique (workspace_id, sha256)
);

create index documents_workspace_updated_idx on public.documents (workspace_id, updated_at);

create trigger documents_touch before update on public.documents
  for each row execute function app_private.touch_updated_at();

alter table public.documents enable row level security;
revoke all on public.documents from public, anon, authenticated;
grant select on public.documents to authenticated;

create policy documents_select_members on public.documents
  for select to authenticated
  using (app_private.member_role(workspace_id) is not null);

-- Adds a document or changes one. p_doc keys: sha256, original_name,
-- file_name, mime, size_bytes, category_code, year, expires_on, status,
-- confidence, source, ocr_text, drive_file_id, drive_link, drive_verified,
-- trashed (true/false). Missing keys keep the stored value.
create function public.save_document(p_workspace_id uuid, p_doc jsonb)
returns public.documents
language plpgsql security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_role text := app_private.member_role(p_workspace_id);
  v_sha  text := lower(coalesce(p_doc ->> 'sha256', ''));
  v_old  public.documents%rowtype;
  v_new  public.documents%rowtype;
  v_trash boolean := (p_doc ->> 'trashed')::boolean;
begin
  if v_user is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if v_role is null or v_role not in ('owner', 'admin', 'uploader') then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select * into v_old from public.documents
  where workspace_id = p_workspace_id and sha256 = v_sha
  for update;

  if not found then
    insert into public.documents (
      workspace_id, sha256, original_name, file_name, mime, size_bytes, category_code, year,
      expires_on, status, confidence, source, ocr_text, drive_file_id, drive_link, drive_verified,
      added_by, trashed_at)
    values (
      p_workspace_id, v_sha, p_doc ->> 'original_name', coalesce(p_doc ->> 'file_name', p_doc ->> 'original_name'),
      coalesce(p_doc ->> 'mime', ''), coalesce((p_doc ->> 'size_bytes')::bigint, 0),
      coalesce(p_doc ->> 'category_code', 'other-documents'), nullif(p_doc ->> 'year', ''),
      (nullif(p_doc ->> 'expires_on', ''))::date, coalesce(p_doc ->> 'status', 'waiting'),
      coalesce((p_doc ->> 'confidence')::smallint, 0), coalesce(p_doc ->> 'source', 'upload'),
      left(coalesce(p_doc ->> 'ocr_text', ''), 4000), nullif(p_doc ->> 'drive_file_id', ''),
      nullif(p_doc ->> 'drive_link', ''), coalesce((p_doc ->> 'drive_verified')::boolean, false),
      v_user, case when coalesce(v_trash, false) then now() end)
    returning * into v_new;
    perform app_private.audit(p_workspace_id, 'document.add', 'document', v_new.id::text,
                              jsonb_build_object('name', v_new.file_name, 'status', v_new.status));
    return v_new;
  end if;

  -- Uploaders may trash, restore or edit what they added; filing and
  -- reviewing waiting documents is open to them too.
  if v_role = 'uploader' and v_old.added_by is distinct from v_user
     and (v_trash is not null and v_trash <> (v_old.trashed_at is not null)
          or v_old.status <> 'waiting') then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  update public.documents d set
    file_name      = coalesce(p_doc ->> 'file_name', d.file_name),
    mime           = coalesce(p_doc ->> 'mime', d.mime),
    category_code  = coalesce(p_doc ->> 'category_code', d.category_code),
    year           = case when p_doc ? 'year' then nullif(p_doc ->> 'year', '') else d.year end,
    expires_on     = case when p_doc ? 'expires_on' then (nullif(p_doc ->> 'expires_on', ''))::date else d.expires_on end,
    status         = coalesce(p_doc ->> 'status', d.status),
    confidence     = coalesce((p_doc ->> 'confidence')::smallint, d.confidence),
    ocr_text       = case when p_doc ? 'ocr_text' then left(coalesce(p_doc ->> 'ocr_text', ''), 4000) else d.ocr_text end,
    drive_file_id  = coalesce(nullif(p_doc ->> 'drive_file_id', ''), d.drive_file_id),
    drive_link     = coalesce(nullif(p_doc ->> 'drive_link', ''), d.drive_link),
    drive_verified = coalesce((p_doc ->> 'drive_verified')::boolean, d.drive_verified),
    trashed_at     = case when v_trash is null then d.trashed_at
                          when v_trash then coalesce(d.trashed_at, now()) else null end
  where d.id = v_old.id
  returning * into v_new;

  if v_new.status is distinct from v_old.status then
    perform app_private.audit(p_workspace_id, 'document.' || case v_new.status when 'filed' then 'file'
      when 'rejected' then 'reject' else 'reopen' end, 'document', v_new.id::text,
      jsonb_build_object('name', v_new.file_name));
  end if;
  if (v_new.trashed_at is null) is distinct from (v_old.trashed_at is null) then
    perform app_private.audit(p_workspace_id,
      case when v_new.trashed_at is null then 'document.restore' else 'document.trash' end,
      'document', v_new.id::text, jsonb_build_object('name', v_new.file_name));
  end if;
  return v_new;
end
$$;

-- Deletes a document for good. It has to be in Trash first.
create function public.delete_document(p_workspace_id uuid, p_sha256 text)
returns void
language plpgsql security definer
set search_path = ''
as $$
declare
  v_role text := app_private.member_role(p_workspace_id);
  v_doc  public.documents%rowtype;
begin
  if auth.uid() is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  select * into v_doc from public.documents
  where workspace_id = p_workspace_id and sha256 = lower(p_sha256)
  for update;
  if not found then
    return;
  end if;
  if v_role is null or not (v_role in ('owner', 'admin')
      or (v_role = 'uploader' and v_doc.added_by = auth.uid())) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if v_doc.trashed_at is null then
    raise exception 'not_in_trash' using errcode = '22023';
  end if;
  delete from public.documents where id = v_doc.id;
  perform app_private.audit(p_workspace_id, 'document.delete', 'document', v_doc.id::text,
                            jsonb_build_object('name', v_doc.file_name));
end
$$;

revoke all on function public.save_document(uuid, jsonb) from public, anon;
revoke all on function public.delete_document(uuid, text) from public, anon;
grant execute on function public.save_document(uuid, jsonb) to authenticated;
grant execute on function public.delete_document(uuid, text) to authenticated;
