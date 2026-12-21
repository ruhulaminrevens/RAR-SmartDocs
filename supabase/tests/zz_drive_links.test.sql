-- Google Drive links: refresh tokens stay in Vault and only the service role reads them.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = warning;
\o /dev/null
grant usage on schema tests to service_role;
grant select, insert on tests.results to service_role;
grant usage on all sequences in schema tests to service_role;
insert into tests.ctx values ('drivestart', (select coalesce(max(n), 0)::text from tests.results));

-- The Edge Function (service role) stores a link for user 12.
set role service_role;
select public.drive_link_save(tests.u(12), 'refresh-one', 'office@example.test');
reset role;

select tests.check('refresh token is kept in Vault, not in the table',
  (select count(*)::text from vault.secrets where secret = 'refresh-one'), '1');
select tests.check('the person sees that Drive is linked',
  tests.value_as(tests.u(12), 'select google_email from public.drive_link_status()'), 'office@example.test');
select tests.check('someone else sees nothing',
  tests.value_as(tests.u(11), 'select count(*)::text from public.drive_link_status()'), '0');
select tests.check('signed-in users cannot read the token',
  tests.try_as(tests.u(12), format('select public.drive_link_token(%L)', tests.u(12))),
  'permission denied for function drive_link_token');
select tests.check('signed-in users cannot save a link for anyone',
  tests.try_as(tests.u(12), format($q$select public.drive_link_save(%L, 'x', 'y')$q$, tests.u(11))),
  'permission denied for function drive_link_save');
select tests.check('anon cannot ask for status',
  tests.try_as(null, 'select * from public.drive_link_status()'), 'permission denied for function drive_link_status');
select tests.check('the table is closed to signed-in users',
  tests.try_as(tests.u(12), 'select count(*) from app_private.drive_links'), 'permission denied for table drive_links');

set role service_role;
select public.drive_link_save(tests.u(12), 'refresh-two', '');
reset role;
select tests.check('linking again replaces the token in place',
  (select string_agg(secret, ',') from vault.secrets where name = 'smartdocs_drive_refresh_' || tests.u(12)::text), 'refresh-two');
select tests.check('an empty email keeps the old one',
  tests.value_as(tests.u(12), 'select google_email from public.drive_link_status()'), 'office@example.test');
set role service_role;
select tests.check('service role reads the current token',
  (select public.drive_link_token(tests.u(12))), 'refresh-two');
select public.drive_link_delete(tests.u(12));
reset role;
select tests.check('unlink removes the row and the Vault secret',
  (select count(*)::text from vault.secrets where name = 'smartdocs_drive_refresh_' || tests.u(12)::text)
    || (select count(*)::text from app_private.drive_links), '00');

\o
\pset format aligned
select n, case when passed then 'PASS' else 'FAIL' end as result, name,
       case when passed then '' else got end as got
from tests.results where n > tests.ctx('drivestart')::int order by n;
set client_min_messages = notice;
do $$
declare f int; t int;
begin
  select count(*) filter (where not passed), count(*) into f, t from tests.results
  where n > tests.ctx('drivestart')::int;
  if f > 0 then raise exception '% of % drive link tests failed', f, t; end if;
  raise notice 'all % drive link tests passed', t;
end $$;
