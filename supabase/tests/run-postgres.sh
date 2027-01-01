#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
container=$(docker run --detach --rm --network none -e POSTGRES_HOST_AUTH_METHOD=trust "${ALUMNI_TEST_POSTGRES_IMAGE:-postgres:17-alpine}")
trap 'docker stop "$container" >/dev/null' EXIT
for attempt in $(seq 1 60); do
  if docker exec "$container" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
run_sql() { docker exec -i "$container" psql -X -q -v ON_ERROR_STOP=1 -U postgres; }
run_sql < supabase/tests/postgres_bootstrap.sql
for migration in supabase/migrations/*.sql; do
  printf 'Applying %s\n' "$(basename "$migration")"
  # Minimal isolated roles and extension shims for core Postgres policy tests.
  sed '/^create extension if not exists pg_net with schema extensions;/d' "$migration" | run_sql
done
docker cp supabase/tests/. "$container:/tmp/"
docker exec "$container" psql -X -q -v ON_ERROR_STOP=1 -U postgres -c "begin" -f /tmp/quota_retention.sql -c "rollback"
docker exec "$container" psql -X -q -v ON_ERROR_STOP=1 -U postgres -f /tmp/community.sql
docker exec "$container" psql -X -q -v ON_ERROR_STOP=1 -U postgres -f /tmp/management_rbac.sql
docker exec "$container" psql -X -q -v ON_ERROR_STOP=1 -U postgres -f /tmp/public_sharing.sql
# Verified import claim tests use synthetic fixture emails only.
docker exec "$container" psql -X -q -v ON_ERROR_STOP=1 -U postgres -f /tmp/alumni_verified_claim.sql

docker exec "$container" psql -X -q -v ON_ERROR_STOP=1 -U postgres -f /tmp/registration_notifications.sql

docker exec "$container" psql -X -q -v ON_ERROR_STOP=1 -U postgres -f /tmp/dashboard_details.sql
docker exec "$container" psql -X -q -v ON_ERROR_STOP=1 -U postgres -f /tmp/default_handles_and_testers.sql
docker exec "$container" psql -X -q -v ON_ERROR_STOP=1 -U postgres -f /tmp/profile_pinned_posts.sql
docker exec "$container" psql -X -q -v ON_ERROR_STOP=1 -U postgres -f /tmp/social_safety.sql

docker exec "$container" psql -X -q -v ON_ERROR_STOP=1 -U postgres -f /tmp/private_inbox.sql
docker exec "$container" psql -X -q -v ON_ERROR_STOP=1 -U postgres -f /tmp/private_inbox_deletion.sql
docker exec "$container" psql -X -q -v ON_ERROR_STOP=1 -U postgres -f /tmp/comment_photos.sql
docker exec "$container" psql -X -q -v ON_ERROR_STOP=1 -U postgres -f /tmp/bulletin_photos.sql
