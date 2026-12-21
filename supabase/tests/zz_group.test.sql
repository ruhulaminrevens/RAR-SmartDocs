-- Company groups: one accept joins every company that invited this email.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = warning;
\o /dev/null
insert into tests.ctx values ('groupstart', (select coalesce(max(n), 0)::text from tests.results));

insert into tests.ctx values ('g1', tests.value_as(tests.u(5), $q$select public.create_workspace('company', 'Group One')$q$));
insert into tests.ctx values ('g2', tests.value_as(tests.u(5), $q$select public.create_workspace('company', 'Group Two')$q$));
insert into tests.ctx values ('g3', tests.value_as(tests.u(5), $q$select public.create_workspace('company', 'Group Three')$q$));
select tests.value_as(tests.u(5), format($q$select public.create_invitation(%L, 'user11@example.test', 'viewer')$q$, tests.ctx('g1')));
select tests.value_as(tests.u(5), format($q$select public.create_invitation(%L, 'user11@example.test', 'uploader')$q$, tests.ctx('g2')));
-- An invitation for someone else stays theirs.
select tests.value_as(tests.u(5), format($q$select public.create_invitation(%L, 'user10@example.test', 'viewer')$q$, tests.ctx('g3')));

select tests.check('one accept joins both companies',
  tests.value_as(tests.u(11), 'select public.accept_my_invitations()::text'), '2');
select tests.check('roles kept per company',
  (select string_agg(w.name || ':' || m.role, ',' order by w.name) from public.workspace_members m
   join public.workspaces w on w.id = m.workspace_id
   where m.user_id = tests.u(11) and w.name like 'Group %'), 'Group One:viewer,Group Two:uploader');
select tests.check('other people''s invitations untouched',
  (select status from public.invitations where workspace_id = tests.ctx('g3')::uuid), 'pending');
select tests.check('running it again joins nothing new',
  tests.value_as(tests.u(11), 'select public.accept_my_invitations()::text'), '0');
select tests.check('anon cannot call it',
  tests.try_as(null, 'select public.accept_my_invitations()'), 'permission denied for function accept_my_invitations');

\o
\pset format aligned
\pset footer off
select n, case when passed then 'PASS' else 'FAIL' end as result, name,
       case when passed then '' else got end as got
from tests.results where n > tests.ctx('groupstart')::int order by n;
set client_min_messages = notice;
do $$
declare f int; t int;
begin
  select count(*) filter (where not passed), count(*) into f, t from tests.results
  where n > tests.ctx('groupstart')::int;
  if f > 0 then raise exception '% of % group tests failed', f, t; end if;
  raise notice 'all % group tests passed', t;
end $$;
