-- RAR SmartDocs — member directory for the Members screen.
-- Members of a workspace may see each other's sign-in email and role.
-- auth.users stays private: this function returns only active members of a
-- workspace the caller belongs to, and nothing for anyone else.

create function public.list_members(p_workspace_id uuid)
returns table (user_id uuid, email text, role text, joined_at timestamptz)
language sql stable security definer
set search_path = ''
as $$
  select m.user_id, u.email::text, m.role, m.joined_at
  from public.workspace_members m
  join auth.users u on u.id = m.user_id
  where m.workspace_id = p_workspace_id
    and m.status = 'active'
    and app_private.member_role(p_workspace_id) is not null
  order by case m.role when 'owner' then 0 when 'admin' then 1 when 'uploader' then 2 else 3 end,
           m.joined_at
$$;

revoke all on function public.list_members(uuid) from public, anon;
grant execute on function public.list_members(uuid) to authenticated;
