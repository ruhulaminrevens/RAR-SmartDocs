-- Every workspace, personal or company, holds up to ten active members,
-- owner included. seat_limit was a generated column (personal 3, company 10);
-- it becomes a plain column fixed at 10 so enforcement stays in one place.
-- Short lock timeout: fail fast instead of queueing behind live sessions.
set local lock_timeout = '4s';
alter table public.workspaces alter column seat_limit drop expression;
alter table public.workspaces alter column seat_limit set default 10;
update public.workspaces set seat_limit = 10 where seat_limit is distinct from 10;
alter table public.workspaces alter column seat_limit set not null,
  add constraint workspaces_fixed_capacity check (seat_limit = 10);
