#!/usr/bin/env bash
# Sets up (or updates) the Amin Studio HR backend on a Supabase project.
#
#   supabase/deploy.sh <project-ref>
#
# Needs a Supabase personal access token for an account with access to the
# project, in SUPABASE_ACCESS_TOKEN (not needed where a proxy injects it).
# Safe to re-run. After the first run, set SETUP_CODE yourself in
# Dashboard > Edge Functions > Secrets, then give it to the owner.
set -euo pipefail
REF="${1:?usage: supabase/deploy.sh <project-ref>}"
API="https://api.supabase.com/v1/projects/$REF"
DIR="$(cd "$(dirname "$0")" && pwd)"
AUTH=()
[ -n "${SUPABASE_ACCESS_TOKEN:-}" ] && AUTH=(-H "Authorization: Bearer $SUPABASE_ACCESS_TOKEN")
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

sql() { # run SQL from stdin
  python3 -c 'import json,sys;print(json.dumps({"query":sys.stdin.read()}))' > "$TMP/q.json"
  code=$(curl -sS -m 180 -o "$TMP/out" -w '%{http_code}' -X POST "$API/database/query" "${AUTH[@]}" \
    -H 'Content-Type: application/json' --data-binary @"$TMP/q.json")
  [ "$code" = 201 ] || { echo "SQL failed ($code): $(cat "$TMP/out")" >&2; exit 1; }
}
secret_exists() { curl -sS -m 60 "$API/secrets" "${AUTH[@]}" | python3 -c "import json,sys;print(any(s['name']==sys.argv[1] for s in json.load(sys.stdin)))" "$1"; }
set_secret() { # name value (value never printed)
  python3 -c 'import json,sys;print(json.dumps([{"name":sys.argv[1],"value":sys.argv[2]}]))' "$1" "$2" > "$TMP/s.json"
  curl -sS -m 60 -o /dev/null -w "secret $1: %{http_code}\n" -X POST "$API/secrets" "${AUTH[@]}" \
    -H 'Content-Type: application/json' --data-binary @"$TMP/s.json"
}
deploy_fn() {
  curl -sS -m 180 -o /dev/null -w "function $1: %{http_code}\n" -X POST "$API/functions/deploy?slug=$1" "${AUTH[@]}" \
    -F "metadata={\"entrypoint_path\":\"index.ts\",\"name\":\"$1\",\"verify_jwt\":false};type=application/json" \
    -F "file=@$DIR/functions/$1/index.ts;filename=index.ts"
}

echo "== migrations"
for f in "$DIR"/migrations/*.sql; do echo "  $(basename "$f")"; sql < "$f"; done

echo "== auth: no public sign-up"
curl -sS -m 60 -o /dev/null -w "auth config: %{http_code}\n" -X PATCH "$API/config/auth" "${AUTH[@]}" \
  -H 'Content-Type: application/json' -d '{"disable_signup": true, "external_anonymous_users_enabled": false}'

echo "== secrets"
# PIN_PEPPER must never change once PINs exist, so only set it when missing.
if [ "$(secret_exists PIN_PEPPER)" = False ]; then set_secret PIN_PEPPER "$(python3 -c 'import secrets;print(secrets.token_urlsafe(48))')"; else echo "PIN_PEPPER: kept"; fi
if [ "$(secret_exists BACKUP_KEY)" = False ]; then
  KEY="$(python3 -c 'import secrets;print(secrets.token_urlsafe(32))')"
  set_secret BACKUP_KEY "$KEY"
  # Same key in Vault for the nightly job.
  # token_urlsafe output is only [A-Za-z0-9_-], so it is safe inside quotes.
  echo "select vault.create_secret('$KEY', 'hr_backup_key') where not exists (select 1 from vault.secrets where name = 'hr_backup_key');" | sql
  unset KEY
else echo "BACKUP_KEY: kept"; fi

echo "== functions"
deploy_fn pin-login
deploy_fn backup

echo "== nightly backup at 02:30 Malaysia time (18:30 UTC)"
sql <<SQL
select cron.unschedule('hr-nightly-backup') where exists (select 1 from cron.job where jobname = 'hr-nightly-backup');
select cron.schedule('hr-nightly-backup', '30 18 * * *', \$job\$
  select net.http_post(
    url := 'https://$REF.supabase.co/functions/v1/backup',
    headers := jsonb_build_object('Content-Type', 'application/json',
      'x-backup-key', (select decrypted_secret from vault.decrypted_secrets where name = 'hr_backup_key')),
    body := '{}'::jsonb,
    timeout_milliseconds := 60000)
\$job\$);
SQL
echo "done. Next: set SETUP_CODE in the dashboard (Edge Functions > Secrets)."
