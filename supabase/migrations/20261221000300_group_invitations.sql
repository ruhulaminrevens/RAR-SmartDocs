-- RAR SmartDocs — company groups: one link joins every company you were invited to.
-- A person invited to several sister companies with the same email accepts
-- one link; the other pending invitations for that verified email are
-- accepted too. Each still goes through the seat-limit trigger; a company
-- that is full is skipped and its invitation stays pending.

create function public.accept_my_invitations()
returns integer
language plpgsql security definer
set search_path = ''
as $$
declare
  v_user   uuid := auth.uid();
  v_email  text;
  v_inv    public.invitations%rowtype;
  v_joined integer := 0;
begin
  if v_user is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  select lower(btrim(u.email)) into v_email from auth.users u where u.id = v_user;
  if v_email is null then
    return 0;
  end if;

  for v_inv in
    select * from public.invitations
    where email_normalized = v_email and status = 'pending' and expires_at > now()
    order by created_at
    for update
  loop
    begin
      insert into public.workspace_members (workspace_id, user_id, role, status)
      values (v_inv.workspace_id, v_user, v_inv.role, 'active')
      on conflict (workspace_id, user_id) do update
        set role = excluded.role, status = 'active'
        where public.workspace_members.status <> 'active'
          and public.workspace_members.role <> 'owner';
      if found then
        v_joined := v_joined + 1;
        perform app_private.audit(v_inv.workspace_id, 'member.join', 'member', v_user::text,
                                  jsonb_build_object('role', v_inv.role));
      end if;
      update public.invitations
      set status = 'accepted', accepted_by = v_user, accepted_at = now()
      where id = v_inv.id;
    exception when others then
      -- Full company (seat limit) or another problem: leave this one pending.
      null;
    end;
  end loop;
  return v_joined;
end
$$;

revoke all on function public.accept_my_invitations() from public, anon;
grant execute on function public.accept_my_invitations() to authenticated;
