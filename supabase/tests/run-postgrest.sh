#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."

network=$(docker network create "alumni-api-test-$$")
db=''
api=''
cleanup() {
  if [ -n "$api" ]; then docker stop "$api" >/dev/null; fi
  if [ -n "$db" ]; then docker stop "$db" >/dev/null; fi
  docker network rm "$network" >/dev/null
}
trap cleanup EXIT

db=$(docker run -d --rm --network "$network" --network-alias database \
  -e POSTGRES_HOST_AUTH_METHOD=trust "${ALUMNI_TEST_POSTGRES_IMAGE:-postgres:17-alpine}")
for attempt in $(seq 1 60); do
  if docker exec "$db" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then break; fi
  sleep 1
done

sql() { docker exec -i "$db" psql -X -q -v ON_ERROR_STOP=1 -U postgres; }
sql < supabase/tests/postgres_bootstrap.sql
for migration in supabase/migrations/*.sql; do
  sed '/^create extension if not exists pg_net with schema extensions;/d' "$migration" | sql
done
sql < supabase/tests/fixtures.sql
sql <<'SQL'
create role authenticator login noinherit;
grant authenticated, anon to authenticator;
SQL

export ALUMNI_TEST_JWT_KEY
ALUMNI_TEST_JWT_KEY=$(python3 -c 'from secrets import token_hex; print(token_hex(32))')
api=$(docker run -d --rm --network "$network" -p 127.0.0.1::3000 \
  -e PGRST_DB_URI="postgres://authenticator@database/postgres" -e PGRST_DB_ANON_ROLE=anon \
  -e PGRST_JWT_SECRET="$ALUMNI_TEST_JWT_KEY" postgrest/postgrest:v12.2.8)
base="http://$(docker port "$api" 3000/tcp)"
for attempt in $(seq 1 30); do
  if curl -fsS -o /dev/null "$base/" 2>/dev/null; then break; fi
  sleep 1
done
python3 supabase/tests/postgrest.py "$base/"

if [[ "${1:-}" == "--media" ]]; then
  ALUMNI_TEST_POSTGREST_URL="$base" node --test cloudflare/media.test.mjs
fi
