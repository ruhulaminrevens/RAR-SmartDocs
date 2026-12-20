-- PostgreSQL 15+ compatible. Preserve column identity, locks, grants and RLS.
-- Run in a transaction. A short lock timeout prevents queueing behind users.
set local lock_timeout = '4s';
alter table public.workspaces alter column seat_limit drop expression;
alter table public.workspaces alter column seat_limit set default 10;
update public.workspaces set seat_limit = 10 where seat_limit is distinct from 10;
alter table public.workspaces alter column seat_limit set not null,
  add constraint workspaces_fixed_capacity check (seat_limit = 10);
