-- Restricted document role-based privacy tests.
-- Runs after foundation.test.sql and team_documents.test.sql.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = warning;
\o /dev/null

insert into tests.ctx values ('rbacstart', (select coalesce(max(n), 0)::text from tests.results));

insert into tests.ctx values ('rbacws',
  tests.value_as(tests.u(1), $q$select public.create_workspace('company', 'Privacy Co Ltd')$q$));
select tests.invite_and_accept(tests.ctx('rbacws')::uuid, tests.u(1), 2, 'admin');
select tests.invite_and_accept(tests.ctx('rbacws')::uuid, tests.u(1), 3, 'uploader');
select tests.invite_and_accept(tests.ctx('rbacws')::uuid, tests.u(1), 4, 'viewer');

-- Owner adds one normal document (Trade License) and one restricted document (NID).
select tests.check('owner adds normal document',
  tests.try_as(tests.u(1), format('select public.save_document(%L, %L::jsonb)', tests.ctx('rbacws'),
               tests.doc('1', ',"status":"filed"'))), 'ok');

select tests.check('owner adds restricted NID document',
  tests.try_as(tests.u(1), format($q$select public.save_document(%L, jsonb_build_object(
    'sha256', %L, 'original_name', 'nid.pdf', 'file_name', 'Owner_NID.pdf',
    'category_code', 'nid', 'status', 'filed', 'ocr_text', ''))$q$,
    tests.ctx('rbacws'), repeat('2', 64))), 'ok');

-- SELECT visibility by role.
select tests.check('owner sees both normal and restricted documents',
  tests.value_as(tests.u(1), format('select count(*)::text from public.documents where workspace_id = %L', tests.ctx('rbacws'))), '2');
select tests.check('admin sees both normal and restricted documents',
  tests.value_as(tests.u(2), format('select count(*)::text from public.documents where workspace_id = %L', tests.ctx('rbacws'))), '2');
select tests.check('uploader sees only non-restricted document',
  tests.value_as(tests.u(3), format('select count(*)::text from public.documents where workspace_id = %L', tests.ctx('rbacws'))), '1');
select tests.check('viewer sees only non-restricted document',
  tests.value_as(tests.u(4), format('select count(*)::text from public.documents where workspace_id = %L', tests.ctx('rbacws'))), '1');
select tests.check('outsider sees zero documents',
  tests.value_as(tests.u(9), format('select count(*)::text from public.documents where workspace_id = %L', tests.ctx('rbacws'))), '0');

-- Uploader write restrictions on sensitive categories.
select tests.check('uploader cannot insert restricted passport document',
  tests.try_as(tests.u(3), format($q$select public.save_document(%L, jsonb_build_object(
    'sha256', %L, 'original_name', 'passport.pdf', 'file_name', 'Passport.pdf',
    'category_code', 'passport', 'status', 'waiting'))$q$,
    tests.ctx('rbacws'), repeat('3', 64))), 'forbidden');

select tests.check('uploader cannot recategorize restricted NID to normal',
  tests.try_as(tests.u(3), format($q$select public.save_document(%L, jsonb_build_object(
    'sha256', %L, 'category_code', 'other-documents'))$q$,
    tests.ctx('rbacws'), repeat('2', 64))), 'forbidden');

select tests.check('uploader cannot recategorize normal document into restricted bank',
  tests.try_as(tests.u(3), format($q$select public.save_document(%L, jsonb_build_object(
    'sha256', %L, 'category_code', 'bank'))$q$,
    tests.ctx('rbacws'), repeat('1', 64))), 'forbidden');

select tests.check('uploader cannot trash restricted document',
  tests.try_as(tests.u(3), format($q$select public.save_document(%L, jsonb_build_object(
    'sha256', %L, 'trashed', true))$q$,
    tests.ctx('rbacws'), repeat('2', 64))), 'forbidden');

-- Admin can manage restricted documents.
select tests.check('admin adds restricted bank document',
  tests.try_as(tests.u(2), format($q$select public.save_document(%L, jsonb_build_object(
    'sha256', %L, 'original_name', 'bank.pdf', 'file_name', 'Bank.pdf',
    'category_code', 'bank', 'status', 'filed'))$q$,
    tests.ctx('rbacws'), repeat('4', 64))), 'ok');

select tests.check('viewer still sees only 1 non-restricted document',
  tests.value_as(tests.u(4), format('select count(*)::text from public.documents where workspace_id = %L', tests.ctx('rbacws'))), '1');

-- Demoting admin to uploader immediately hides restricted documents.
select tests.check('owner demotes admin to uploader',
  tests.try_as(tests.u(1), format('select public.change_member_role(%L, %L, %L)', tests.ctx('rbacws'), tests.u(2), 'uploader')), 'ok');
select tests.check('demoted member sees only non-restricted document',
  tests.value_as(tests.u(2), format('select count(*)::text from public.documents where workspace_id = %L', tests.ctx('rbacws'))), '1');
select tests.check('demoted member cannot trash restricted bank doc they added',
  tests.try_as(tests.u(2), format($q$select public.save_document(%L, jsonb_build_object(
    'sha256', %L, 'trashed', true))$q$,
    tests.ctx('rbacws'), repeat('4', 64))), 'forbidden');

\o
\pset format aligned
\pset footer off
select n, case when passed then 'PASS' else 'FAIL' end as result, name,
       case when passed then '' else got end as got
from tests.results where n > tests.ctx('rbacstart')::int order by n;
set client_min_messages = notice;
do $$
declare f int; t int;
begin
  select count(*) filter (where not passed), count(*) into f, t from tests.results
  where n > tests.ctx('rbacstart')::int;
  if f > 0 then raise exception '% of % restricted RBAC tests failed', f, t; end if;
  raise notice 'all % restricted RBAC tests passed', t;
end $$;
