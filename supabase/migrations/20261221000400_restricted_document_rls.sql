-- RAR SmartDocs — Role-based privacy for restricted document categories.
-- Sensitive categories (NID, Passport, Birth/Marriage, Deed, Visa, Identity,
-- Medical Reports, Bank) are visible and writable ONLY to workspace owners
-- and admins in team vaults. Uploaders and viewers cannot select, search,
-- insert, recategorize, trash, or delete restricted documents.

create or replace function app_private.is_restricted_category(p_code text)
returns boolean
language sql immutable
set search_path = ''
as $$
  select coalesce(lower(btrim(p_code)), '') in (
    'nid',
    'passport',
    'birth',
    'marriage',
    'deed',
    'visa',
    'identity',
    'health',
    'bank'
  )
$$;

revoke all on function app_private.is_restricted_category(text) from public, anon;
grant execute on function app_private.is_restricted_category(text) to authenticated;

create index if not exists documents_workspace_category_idx
  on public.documents (workspace_id, category_code);

drop policy if exists documents_select_members on public.documents;

create policy documents_select_members on public.documents
  for select to authenticated
  using (
    (select app_private.member_role(workspace_id)) in ('owner', 'admin')
    or (
      (select app_private.member_role(workspace_id)) is not null
      and not app_private.is_restricted_category(category_code)
    )
  );

create or replace function public.save_document(p_workspace_id uuid, p_doc jsonb)
returns public.documents
language plpgsql security definer
set search_path = ''
as $$
declare
  v_user   uuid := auth.uid();
  v_role   text := app_private.member_role(p_workspace_id);
  v_sha    text := lower(coalesce(p_doc ->> 'sha256', ''));
  v_old    public.documents%rowtype;
  v_new    public.documents%rowtype;
  v_trash  boolean := (p_doc ->> 'trashed')::boolean;
  v_target text;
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
    v_target := coalesce(p_doc ->> 'category_code', 'other-documents');
    if v_role not in ('owner', 'admin') and app_private.is_restricted_category(v_target) then
      raise exception 'forbidden' using errcode = '42501';
    end if;

    insert into public.documents (
      workspace_id, sha256, original_name, file_name, mime, size_bytes, category_code, year,
      expires_on, status, confidence, source, ocr_text, drive_file_id, drive_link, drive_verified,
      added_by, trashed_at)
    values (
      p_workspace_id, v_sha, p_doc ->> 'original_name', coalesce(p_doc ->> 'file_name', p_doc ->> 'original_name'),
      coalesce(p_doc ->> 'mime', ''), coalesce((p_doc ->> 'size_bytes')::bigint, 0),
      v_target, nullif(p_doc ->> 'year', ''),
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

  v_target := coalesce(p_doc ->> 'category_code', v_old.category_code);
  if v_role not in ('owner', 'admin')
     and (app_private.is_restricted_category(v_old.category_code)
          or app_private.is_restricted_category(v_target)) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  -- Uploaders may trash, restore or edit what they added; filing and
  -- reviewing waiting documents is open to them too (non-restricted only).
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

create or replace function public.delete_document(p_workspace_id uuid, p_sha256 text)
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
  if app_private.is_restricted_category(v_doc.category_code) and v_role not in ('owner', 'admin') then
    raise exception 'forbidden' using errcode = '42501';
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
