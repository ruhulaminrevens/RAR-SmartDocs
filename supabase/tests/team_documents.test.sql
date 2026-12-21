-- Team documents: members share one list, roles limit writes, RLS isolates.
-- Runs after foundation.test.sql (uses its tests schema and helpers).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = warning;
\o /dev/null

insert into tests.ctx values ('docstart', (select coalesce(max(n), 0)::text from tests.results));

insert into tests.ctx values ('teamws',
  tests.value_as(tests.u(1), $q$select public.create_workspace('company', 'Team Docs Ltd')$q$));
select tests.invite_and_accept(tests.ctx('teamws')::uuid, tests.u(1), 2, 'uploader');
select tests.invite_and_accept(tests.ctx('teamws')::uuid, tests.u(1), 3, 'viewer');

create function tests.doc(p_sha_char text, p_extra text default '') returns text language sql as $$
  select format($j${"sha256":"%s","original_name":"a.pdf","file_name":"Trade License 2026.pdf","mime":"application/pdf","size_bytes":10,"category_code":"trade-license","year":"2026","expires_on":"2027-06-30","status":"waiting","confidence":70,"source":"upload","ocr_text":"trade licence"%s}$j$,
    repeat(p_sha_char, 64), p_extra)
$$;

select tests.check('uploader adds a document',
  tests.try_as(tests.u(2), format('select public.save_document(%L, %L::jsonb)', tests.ctx('teamws'), tests.doc('a'))), 'ok');
select tests.check('owner sees it',
  tests.value_as(tests.u(1), format('select file_name from public.documents where workspace_id = %L', tests.ctx('teamws'))),
  'Trade License 2026.pdf');
select tests.check('viewer sees it',
  tests.value_as(tests.u(3), format('select count(*)::text from public.documents where workspace_id = %L', tests.ctx('teamws'))), '1');
select tests.check('outsider sees nothing',
  tests.value_as(tests.u(9), $q$select count(*)::text from public.documents$q$), '0');
select tests.check('viewer cannot add',
  tests.try_as(tests.u(3), format('select public.save_document(%L, %L::jsonb)', tests.ctx('teamws'), tests.doc('b'))), 'forbidden');
select tests.check('outsider cannot add',
  tests.try_as(tests.u(9), format('select public.save_document(%L, %L::jsonb)', tests.ctx('teamws'), tests.doc('b'))), 'forbidden');
select tests.check('direct insert denied',
  tests.try_as(tests.u(1), format($q$insert into public.documents (workspace_id, sha256, original_name, file_name, category_code) values (%L, %L, 'x', 'x', 'x')$q$,
               tests.ctx('teamws'), repeat('c', 64))), 'permission denied for table documents');

select tests.check('same file again is the same document',
  tests.try_as(tests.u(1), format('select public.save_document(%L, %L::jsonb)', tests.ctx('teamws'),
               tests.doc('a', ',"status":"filed","confidence":100'))), 'ok');
select tests.check('one row, filed by owner',
  (select count(*)::text || '/' || max(status) from public.documents where workspace_id = tests.ctx('teamws')::uuid), '1/filed');
select tests.check('added_by stays the first uploader',
  (select (added_by = tests.u(2))::text from public.documents where workspace_id = tests.ctx('teamws')::uuid), 'true');
select tests.check('file action is audited',
  (select count(*)::text from public.audit_events where workspace_id = tests.ctx('teamws')::uuid and action = 'document.file'), '1');

-- Owner adds a second one; the uploader may not trash it.
select tests.value_as(tests.u(1), format('select (public.save_document(%L, %L::jsonb)).id::text', tests.ctx('teamws'), tests.doc('d', ',"status":"filed"')));
select tests.check('uploader cannot trash the owner''s document',
  tests.try_as(tests.u(2), format($q$select public.save_document(%L, jsonb_build_object('sha256', %L, 'trashed', true))$q$,
               tests.ctx('teamws'), repeat('d', 64))), 'forbidden');
select tests.check('uploader cannot delete the owner''s document',
  tests.try_as(tests.u(2), format('select public.delete_document(%L, %L)', tests.ctx('teamws'), repeat('d', 64))), 'forbidden');
select tests.check('delete needs Trash first',
  tests.try_as(tests.u(1), format('select public.delete_document(%L, %L)', tests.ctx('teamws'), repeat('d', 64))), 'not_in_trash');
select tests.check('owner trashes',
  tests.try_as(tests.u(1), format($q$select public.save_document(%L, jsonb_build_object('sha256', %L, 'trashed', true))$q$,
               tests.ctx('teamws'), repeat('d', 64))), 'ok');
select tests.check('trashed_at set, other fields kept',
  (select (trashed_at is not null)::text || '/' || file_name from public.documents where sha256 = repeat('d', 64)), 'true/Trade License 2026.pdf');
select tests.check('owner deletes for good',
  tests.try_as(tests.u(1), format('select public.delete_document(%L, %L)', tests.ctx('teamws'), repeat('d', 64))), 'ok');
select tests.check('row gone',
  (select count(*)::text from public.documents where sha256 = repeat('d', 64)), '0');

select tests.check('bad sha rejected',
  (tests.try_as(tests.u(1), format($q$select public.save_document(%L, '{"sha256":"zz","original_name":"x"}'::jsonb)$q$, tests.ctx('teamws'))) like '%documents_sha256_check%')::text, 'true');
select tests.check('drive link must be Google Drive',
  (tests.try_as(tests.u(1), format('select public.save_document(%L, %L::jsonb)', tests.ctx('teamws'),
               tests.doc('e', ',"drive_link":"https://evil.example/x"'))) like '%drive_link_check%')::text, 'true');
select tests.check('removed member loses access',
  tests.try_as(tests.u(1), format('select public.remove_member(%L, %L)', tests.ctx('teamws'), tests.u(3))), 'ok');
select tests.check('removed viewer sees nothing',
  tests.value_as(tests.u(3), format('select count(*)::text from public.documents where workspace_id = %L', tests.ctx('teamws'))), '0');

\o
\pset format aligned
\pset footer off
select n, case when passed then 'PASS' else 'FAIL' end as result, name,
       case when passed then '' else got end as got
from tests.results where n > tests.ctx('docstart')::int order by n;
set client_min_messages = notice;
do $$
declare f int; t int;
begin
  select count(*) filter (where not passed), count(*) into f, t from tests.results
  where n > tests.ctx('docstart')::int;
  if f > 0 then raise exception '% of % document tests failed', f, t; end if;
  raise notice 'all % document tests passed', t;
end $$;
