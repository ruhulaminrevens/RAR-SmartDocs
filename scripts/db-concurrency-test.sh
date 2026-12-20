#!/usr/bin/env bash
# Seat-limit race test: two users accept invitations for the last seat of a
# personal workspace at the same time. Exactly one may succeed.
# Run after scripts/db-test.sh (uses its database and synthetic users).
set -euo pipefail
BASE_URL="${DATABASE_URL:-postgresql://postgres@localhost:5432/postgres}"
TEST_DB="${TEST_DB:-smartdocs_test}"
URL="$(printf '%s' "$BASE_URL" | sed -E "s#/[^/?]*(\?|$)#/$TEST_DB\1#")"
q() { psql "$URL" -v ON_ERROR_STOP=1 -qtA -c "$1"; }

OWNER=00000000-0000-0000-0000-000000000006
WS=$(psql "$URL" -qtA -v ON_ERROR_STOP=1 <<SQL
select set_config('request.jwt.claim.sub','$OWNER',false) \gset
set role authenticated;
select public.create_workspace('personal','Race Test');
SQL
)
WS=$(echo "$WS" | tail -1)
invite() {
psql "$URL" -qtA -v ON_ERROR_STOP=1 <<SQL | tail -1
select set_config('request.jwt.claim.sub','$OWNER',false) \gset
set role authenticated;
select public.create_invitation('$WS','$1','viewer');
SQL
}
T7=$(invite user07@example.test); T8=$(invite user08@example.test); T9=$(invite user09@example.test)

accept() { # $1 uid, $2 token, $3 hold seconds
psql "$URL" -qtA -v ON_ERROR_STOP=1 2>&1 <<SQL | grep -Eo 'seat_limit_reached|^[0-9a-f-]{36}$' || true
begin;
select set_config('request.jwt.claim.sub','$1',true) \gset
set local role authenticated;
select public.accept_invitation('$2');
select pg_sleep($3);
commit;
SQL
}
accept 00000000-0000-0000-0000-000000000007 "$T7" 0 >/dev/null   # 2 of 10 seats used
for i in 01 02 03 04 05 10 11; do
  token=$(invite "user$i@example.test")
  [[ $(accept "00000000-0000-0000-0000-0000000000$i" "$token" 0) = "$WS" ]]
done
accept 00000000-0000-0000-0000-000000000008 "$T8" 2 > /tmp/race_a &
sleep 0.5
accept 00000000-0000-0000-0000-000000000009 "$T9" 0 > /tmp/race_b
wait
A=$(cat /tmp/race_a); B=$(cat /tmp/race_b)
ACTIVE=$(q "select count(*) from public.workspace_members where workspace_id='$WS' and status='active'")
echo "session A: ${A:-error}"; echo "session B: ${B:-error}"; echo "active members: $ACTIVE"
if [ "$ACTIVE" = "10" ] && [ "$B" = "seat_limit_reached" ] && [ "$A" = "$WS" ]; then
  echo "PASS concurrent last-seat accept"; else echo "FAIL concurrent last-seat accept"; exit 1; fi
