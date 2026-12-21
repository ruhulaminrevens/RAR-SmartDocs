-- Phase 01 foundation tests: seat limits, roles, invitations, RLS isolation.
-- Synthetic users only. Run with scripts/db-test.sh.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = warning;

create schema tests;
grant usage on schema tests to authenticated, anon;

-- Run a statement as a given user (or anon when uid is null) and return the
-- error message, or 'ok' when it succeeds.
create function tests.try_as(p_uid uuid, p_sql text) returns text
language plpgsql as $$
declare v_role text := case when p_uid is null then 'anon' else 'authenticated' end;
begin
  perform set_config('request.jwt.claim.sub', coalesce(p_uid::text, ''), true);
  execute format('set local role %I', v_role);
  begin
    execute p_sql;
  exception when others then
    execute 'reset role';
    return sqlerrm;
  end;
  execute 'reset role';
  return 'ok';
end $$;

create function tests.value_as(p_uid uuid, p_sql text) returns text
language plpgsql as $$
declare v text;
begin
  perform set_config('request.jwt.claim.sub', coalesce(p_uid::text, ''), true);
  execute 'set local role authenticated';
  execute p_sql into v;
  execute 'reset role';
  return v;
end $$;

create table tests.results (n serial, name text, passed boolean, got text);
create function tests.check(p_name text, p_got text, p_want text) returns void
language sql as $$ insert into tests.results (name, passed, got) values (p_name, p_got = p_want, p_got) $$;

create table tests.ctx (k text primary key, v text);
create function tests.ctx(p_k text) returns text language sql as $$ select v from tests.ctx where k = p_k $$;

-- Synthetic users u01..u12 (u01 = Alice, owner)
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000000' || lpad(i::text, 2, '0'))::uuid,
       'user' || lpad(i::text, 2, '0') || '@example.test'
from generate_series(1, 12) i;

create function tests.u(i int) returns uuid language sql immutable as
$$ select ('00000000-0000-0000-0000-0000000000' || lpad(i::text, 2, '0'))::uuid $$;

-- Helper: owner/admin invites user i, user i accepts. Returns accept result.
create function tests.invite_and_accept(p_ws uuid, p_inviter uuid, p_i int, p_role text) returns text
language plpgsql as $$
declare v_token text;
begin
  v_token := tests.value_as(p_inviter, format('select public.create_invitation(%L, %L, %L)',
                            p_ws, 'user' || lpad(p_i::text, 2, '0') || '@example.test', p_role));
  return tests.try_as(tests.u(p_i), format('select public.accept_invitation(%L)', v_token));
exception when others then
  execute 'reset role';
  return sqlerrm;
end $$;

\o /dev/null
-- 1. Anonymous cannot create a workspace
select tests.check('anon cannot create workspace',
  tests.try_as(null, $q$select public.create_workspace('personal', 'X')$q$),
  'permission denied for function create_workspace');

-- 2. Alice creates a personal workspace
insert into tests.ctx values ('personal',
  tests.value_as(tests.u(1), $q$select public.create_workspace('personal', 'Alice Family')$q$));
select tests.check('personal seat_limit is 10',
  (select seat_limit::text from public.workspaces where id = tests.ctx('personal')::uuid), '10');
select tests.check('creator is active owner',
  (select role || '/' || status from public.workspace_members
   where workspace_id = tests.ctx('personal')::uuid and user_id = tests.u(1)), 'owner/active');

-- 3. RLS isolation: Bob sees nothing of Alice's workspace
select tests.check('non-member sees no workspace',
  tests.value_as(tests.u(2), $q$select count(*)::text from public.workspaces$q$), '0');
select tests.check('non-member sees no members',
  tests.value_as(tests.u(2), $q$select count(*)::text from public.workspace_members$q$), '0');
select tests.check('owner sees own workspace',
  tests.value_as(tests.u(1), $q$select count(*)::text from public.workspaces$q$), '1');

-- 4. No direct writes from clients
select tests.check('direct member insert denied',
  tests.try_as(tests.u(2), format($q$insert into public.workspace_members (workspace_id, user_id, role) values (%L, %L, 'admin')$q$,
               tests.ctx('personal'), tests.u(2))),
  'permission denied for table workspace_members');
select tests.check('direct workspace update denied',
  tests.try_as(tests.u(1), $q$update public.workspaces set name = 'x'$q$),
  'permission denied for table workspaces');

-- 5. Invitation flow and email binding
insert into tests.ctx values ('tok_u02',
  tests.value_as(tests.u(1), format($q$select public.create_invitation(%L, ' USER02@Example.test ', 'uploader')$q$, tests.ctx('personal'))));
select tests.check('other user cannot use someone else''s invite',
  tests.try_as(tests.u(4), format('select public.accept_invitation(%L)', tests.ctx('tok_u02'))),
  'invitation_email_mismatch');
select tests.check('invitee accepts',
  tests.try_as(tests.u(2), format('select public.accept_invitation(%L)', tests.ctx('tok_u02'))), 'ok');
select tests.check('token cannot be reused',
  tests.try_as(tests.u(2), format('select public.accept_invitation(%L)', tests.ctx('tok_u02'))),
  'invitation_invalid');
select tests.check('wrong token rejected',
  tests.try_as(tests.u(3), $q$select public.accept_invitation('not-a-token')$q$), 'invitation_invalid');
select tests.check('raw token not stored',
  (select count(*)::text from public.invitations where token_hash = convert_to(tests.ctx('tok_u02'), 'UTF8')), '0');

-- 6. Role checks
select tests.check('uploader cannot invite',
  tests.try_as(tests.u(2), format($q$select public.create_invitation(%L, 'user05@example.test', 'viewer')$q$, tests.ctx('personal'))),
  'forbidden');
select tests.check('uploader cannot read invitations',
  tests.value_as(tests.u(2), $q$select count(*)::text from public.invitations$q$), '0');
select tests.check('owner reads invitations',
  (select (tests.value_as(tests.u(1), $q$select count(*)::text from public.invitations$q$)::int > 0)::text), 'true');

-- 7. Personal seat limit (10 incl. owner)
-- Invite u04 now while 2 seats used, then fill the 3rd seat with u03.
insert into tests.ctx values ('tok_u04',
  tests.value_as(tests.u(1), format($q$select public.create_invitation(%L, 'user04@example.test', 'viewer')$q$, tests.ctx('personal'))));
select tests.check('third member joins personal workspace',
  tests.invite_and_accept(tests.ctx('personal')::uuid, tests.u(1), 3, 'viewer'), 'ok');
select tests.check('personal seats 4 to 10 accepted',
  (select string_agg(distinct tests.invite_and_accept(tests.ctx('personal')::uuid, tests.u(1), i, 'viewer'), ',')
   from generate_series(6, 12) i), 'ok');
select tests.check('new invite refused when personal workspace full',
  tests.try_as(tests.u(1), format($q$select public.create_invitation(%L, 'user05@example.test', 'viewer')$q$, tests.ctx('personal'))),
  'seat_limit_reached');
select tests.check('earlier invite cannot exceed limit on accept',
  tests.try_as(tests.u(4), format('select public.accept_invitation(%L)', tests.ctx('tok_u04'))),
  'seat_limit_reached');
select tests.check('personal workspace has exactly 10 active',
  (select count(*)::text from public.workspace_members where workspace_id = tests.ctx('personal')::uuid and status = 'active'), '10');

-- 8. Removal frees a seat and revokes visibility
select tests.check('owner cannot be removed',
  tests.try_as(tests.u(2), format('select public.remove_member(%L, %L)', tests.ctx('personal'), tests.u(1))), 'forbidden');
select tests.check('uploader cannot remove others',
  tests.try_as(tests.u(2), format('select public.remove_member(%L, %L)', tests.ctx('personal'), tests.u(3))), 'forbidden');
select tests.check('owner removes viewer',
  tests.try_as(tests.u(1), format('select public.remove_member(%L, %L)', tests.ctx('personal'), tests.u(3))), 'ok');
select tests.check('removed member loses access',
  tests.value_as(tests.u(3), $q$select count(*)::text from public.workspaces$q$), '0');
select tests.check('pending invite accepted after seat freed',
  tests.try_as(tests.u(4), format('select public.accept_invitation(%L)', tests.ctx('tok_u04'))), 'ok');

-- 9. Company workspace: 10 seats incl. owner
insert into tests.ctx values ('company',
  tests.value_as(tests.u(1), $q$select public.create_workspace('company', 'Pilot Company Ltd')$q$));
select tests.check('company seat_limit is 10',
  (select seat_limit::text from public.workspaces where id = tests.ctx('company')::uuid), '10');
select tests.check('admin joins company', tests.invite_and_accept(tests.ctx('company')::uuid, tests.u(1), 2, 'admin'), 'ok');
select tests.check('admin cannot invite another admin',
  tests.try_as(tests.u(2), format($q$select public.create_invitation(%L, 'user03@example.test', 'admin')$q$, tests.ctx('company'))),
  'forbidden');
select tests.check('members 3..10 join company',
  (select string_agg(distinct tests.invite_and_accept(tests.ctx('company')::uuid, tests.u(2), i, 'uploader'), ',')
   from generate_series(3, 10) i), 'ok');
select tests.check('11th company member refused',
  tests.invite_and_accept(tests.ctx('company')::uuid, tests.u(1), 11, 'viewer'), 'seat_limit_reached');
select tests.check('company has exactly 10 active',
  (select count(*)::text from public.workspace_members where workspace_id = tests.ctx('company')::uuid and status = 'active'), '10');

-- 10. Role changes
select tests.check('admin cannot promote to admin',
  tests.try_as(tests.u(2), format($q$select public.change_member_role(%L, %L, 'admin')$q$, tests.ctx('company'), tests.u(3))), 'forbidden');
select tests.check('admin can make uploader a viewer',
  tests.try_as(tests.u(2), format($q$select public.change_member_role(%L, %L, 'viewer')$q$, tests.ctx('company'), tests.u(3))), 'ok');
select tests.check('admin cannot change owner',
  tests.try_as(tests.u(2), format($q$select public.change_member_role(%L, %L, 'viewer')$q$, tests.ctx('company'), tests.u(1))), 'forbidden');

-- 11. Expired invitation
select tests.check('member may leave a workspace', tests.try_as(tests.u(4), format('select public.remove_member(%L, %L)', tests.ctx('personal'), tests.u(4))), 'ok');
insert into tests.ctx values ('tok_exp',
  tests.value_as(tests.u(1), format($q$select public.create_invitation(%L, 'user05@example.test', 'viewer')$q$, tests.ctx('personal'))));
update public.invitations set expires_at = now() - interval '1 minute'
where token_hash = sha256(convert_to(tests.ctx('tok_exp'), 'UTF8'));
select tests.check('expired invite rejected',
  tests.try_as(tests.u(5), format('select public.accept_invitation(%L)', tests.ctx('tok_exp'))), 'invitation_expired');

-- 12. Audit scoping
select tests.check('audit recorded joins',
  (select (count(*) >= 10)::text from public.audit_events where action = 'member.join'), 'true');
select tests.check('viewer sees no audit',
  tests.value_as(tests.u(3), $q$select count(*)::text from public.audit_events$q$), '0');
select tests.check('workspaces are isolated from each other for a member of one',
  tests.value_as(tests.u(5), $q$select count(*)::text from public.workspaces$q$), '1');

-- 13. Member directory
insert into auth.users (id, email) values (tests.u(13), 'user13@example.test');
select tests.check('directory lists the owner first',
  tests.value_as(tests.u(3), format($q$select email from public.list_members(%L) limit 1$q$, tests.ctx('company'))), 'user01@example.test');
select tests.check('directory matches active members',
  tests.value_as(tests.u(1), format($q$select ((select count(*) from public.list_members(%L)) = (select count(*) from public.workspace_members where workspace_id = %L and status = 'active'))::text$q$, tests.ctx('company'), tests.ctx('company'))), 'true');
select tests.check('outsider sees no directory',
  tests.value_as(tests.u(13), format($q$select count(*)::text from public.list_members(%L)$q$, tests.ctx('company'))), '0');
select tests.check('anon cannot read directory',
  (tests.try_as(null, format($q$select * from public.list_members(%L)$q$, tests.ctx('company'))) like 'permission denied%')::text, 'true');

-- 14. Mail server settings (platform admins only; password kept in Vault)
insert into app_private.platform_admins (user_id) values (tests.u(1));
select tests.check('admin flag for admin', tests.value_as(tests.u(1), $q$select public.is_platform_admin()::text$q$), 'true');
select tests.check('admin flag for others', tests.value_as(tests.u(2), $q$select public.is_platform_admin()::text$q$), 'false');
select tests.check('non-admin cannot save mail settings',
  tests.try_as(tests.u(2), $q$select public.save_mail_settings('smtp.example.test', 465, 'a@example.test', 'pw', 'a@example.test', 'X')$q$), 'forbidden');
select tests.check('anon cannot save mail settings',
  (tests.try_as(null, $q$select public.save_mail_settings('smtp.example.test', 465, 'a@example.test', 'pw', 'a@example.test', 'X')$q$) like 'permission denied%')::text, 'true');
select tests.check('port 587 refused',
  tests.try_as(tests.u(1), $q$select public.save_mail_settings('smtp.example.test', 587, 'a@example.test', 'pw', 'a@example.test', 'X')$q$), 'port_not_allowed');
select tests.check('first save needs a password',
  tests.try_as(tests.u(1), $q$select public.save_mail_settings('smtp.example.test', 465, 'a@example.test', '', 'a@example.test', 'X')$q$), 'password_required');
select tests.check('admin saves mail settings',
  tests.try_as(tests.u(1), $q$select public.save_mail_settings('SMTP.Example.test', 465, 'a@example.test', 's3cret-pw', 'A@Example.test', 'SmartDocs')$q$), 'ok');
select tests.check('saving again without a password keeps it',
  tests.try_as(tests.u(1), $q$select public.save_mail_settings('smtp.example.test', 2525, 'a@example.test', null, 'a@example.test', 'SmartDocs')$q$), 'ok');
select tests.check('admin reads settings without the password',
  tests.value_as(tests.u(1), $q$select host || '|' || port || '|' || has_password from public.get_mail_settings()$q$), 'smtp.example.test|2525|true');
select tests.check('non-admin cannot read settings',
  tests.try_as(tests.u(2), $q$select * from public.get_mail_settings()$q$), 'forbidden');
select tests.check('signed-in user cannot read the service config',
  (tests.try_as(tests.u(1), $q$select * from public.mail_config_for_service()$q$) like 'permission denied%')::text, 'true');
select tests.check('service config returns the stored password',
  (select password from public.mail_config_for_service()), 's3cret-pw');
select tests.check('password is not in the settings table',
  (select count(*)::text from app_private.mail_settings s where row(s.*)::text like '%s3cret-pw%'), '0');

-- 15. Mail rate limit and invitation lookup for the mail function
select public.mail_log_add('signin', 'User12@Example.test', true);
select tests.check('second mail within a minute waits', public.mail_rate_check('user12@example.test'), 'too_soon');
select tests.check('other address may get mail', public.mail_rate_check('user11@example.test'), 'ok');
insert into tests.ctx values ('mailws',
  tests.value_as(tests.u(13), $q$select public.create_workspace('company', 'Mail Test Ltd')$q$));
insert into tests.ctx values ('tok_mail',
  tests.value_as(tests.u(13), format($q$select public.create_invitation(%L, 'user12@example.test', 'viewer')$q$, tests.ctx('mailws'))));
select tests.check('manager can mail own invitation',
  (select email || '|' || workspace_name from public.invitation_for_mail(tests.ctx('tok_mail'), tests.u(13))), 'user12@example.test|Mail Test Ltd');
select tests.check('others cannot mail that invitation',
  (select count(*)::text from public.invitation_for_mail(tests.ctx('tok_mail'), tests.u(2))), '0');
select tests.check('signed-in user cannot call the invitation lookup',
  (tests.try_as(tests.u(13), format('select * from public.invitation_for_mail(%L, %L)', tests.ctx('tok_mail'), tests.u(13))) like 'permission denied%')::text, 'true');

-- Report
\o
\pset format aligned
\pset footer off
select n, case when passed then 'PASS' else 'FAIL' end as result, name,
       case when passed then '' else got end as got
from tests.results order by n;
set client_min_messages = notice;
do $$
declare f int; t int;
begin
  select count(*) filter (where not passed), count(*) into f, t from tests.results;
  if f > 0 then raise exception '% of % tests failed', f, t; end if;
  raise notice 'all % tests passed', t;
end $$;
