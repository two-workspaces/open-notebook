#!/bin/sh
# Railway wrapper for the official lfnovo/open_notebook image. In order:
#   1. too little memory, no app password, no encryption key or a bad SurrealDB address
#      -> notice page, nothing started (Open Notebook with no password is open to anyone)
#   2. sign in to SurrealDB with the app's own client: wrong user/password or no answer
#      -> notice page, retried every 15 s, so the app starts by itself once the database answers
#   3. upstream's entrypoint + supervisord (API, worker, Next.js frontend) as in the image;
#      the API runs its database migrations at start
#   4. if supervisord stops (a program that can't start makes it stop, see
#      fatal-listener.py), a notice page says so and it is started again
# The notice page answers 200 on every path, so the deploy stays green and shows the reason.
set -u
R=/usr/local/share/railway
NOTICE=/tmp/railway-notice.txt
MIN_MB="${OPEN_NOTEBOOK_MIN_MEMORY_MB:-900}"
DB_WAIT_SEC="${DB_WAIT_SEC:-120}"
export PORT=8502   # the frontend's port is fixed in upstream's supervisord.conf
cd /app || exit 1

log() { echo "[railway] $*"; }
notice_pid=""
app_pid=""
stopping=0

show_notice() { # title, body (paragraphs separated by blank lines)
  printf '%s\n%s\n' "$1" "$2" > "$NOTICE"
  if [ -z "$notice_pid" ] || ! kill -0 "$notice_pid" 2>/dev/null; then
    /usr/local/bin/python3 "$R/notice.py" "$NOTICE" &
    notice_pid=$!
  fi
}
stop_notice() {
  if [ -n "$notice_pid" ]; then
    kill "$notice_pid" 2>/dev/null; wait "$notice_pid" 2>/dev/null; notice_pid=""
  fi
}
stop_all() {
  stopping=1
  [ -n "$app_pid" ] && kill -TERM "$app_pid" 2>/dev/null
  stop_notice
  [ -n "$app_pid" ] && wait "$app_pid" 2>/dev/null
  exit 0
}
trap stop_all TERM INT

hold() { # title, body: show the notice until the next deploy
  log "$1"
  printf '%s\n' "$2" | sed '/^$/d; s/^/[railway]   /'
  show_notice "$1" "$2"
  while :; do sleep 3600 & wait $!; done
}

# Empty template variables (unused provider keys) are dropped, so upstream doesn't list
# them as "detected".
for v in OPENAI_API_KEY ANTHROPIC_API_KEY GOOGLE_API_KEY GEMINI_API_KEY OPENROUTER_API_KEY \
         GROQ_API_KEY MISTRAL_API_KEY DEEPSEEK_API_KEY OLLAMA_API_BASE API_URL CORS_ORIGINS; do
  eval "val=\${$v-unset}"
  [ -z "$val" ] && unset "$v"
done

# 1. Memory. The API and the worker are two Python processes with the same AI libraries
#    loaded, plus the Next.js server.
lim=$(cat /sys/fs/cgroup/memory.max 2>/dev/null || echo max)
if [ "$lim" != max ] && [ "$lim" -lt $((MIN_MB * 1024 * 1024)) ]; then
  hold "Open Notebook needs more memory" "This service has $((lim / 1024 / 1024)) MB. Open Notebook runs its API and its background worker (two Python processes with the AI libraries loaded) and a Next.js web server, and needs at least ${MIN_MB} MB: processing a PDF takes it to about 750 MB, and below that the processes are killed mid-job.

Give this service 1 GB or more in Railway (Settings, Resources) and redeploy. On the Free plan (0.5 GB per service) Open Notebook doesn't fit. SurrealDB is a separate service and doesn't count here."
fi

secret_set() { # NAME: the variable or NAME_FILE (Docker secret) holds a value
  eval "f=\${${1}_FILE:-}; val=\${$1:-}"
  if [ -n "$f" ] && [ -r "$f" ] && grep -q '[^[:space:]]' "$f"; then return 0; fi
  [ -n "$val" ]
}
if ! secret_set OPEN_NOTEBOOK_PASSWORD; then
  hold "Open Notebook needs a password" "OPEN_NOTEBOOK_PASSWORD is empty. Without it Open Notebook turns sign-in off, and anyone who finds this address could read your notebooks and use your AI provider keys. Nothing has been started.

Set OPEN_NOTEBOOK_PASSWORD to a long password (the template generates one with \`\${{secret(24)}}\`) and redeploy."
fi
if [ -z "${OPEN_NOTEBOOK_PASSWORD_FILE:-}" ] && [ "${#OPEN_NOTEBOOK_PASSWORD}" -lt 12 ]; then
  hold "Open Notebook needs a longer password" "OPEN_NOTEBOOK_PASSWORD is shorter than 12 characters. It is the only thing between the internet and your notebooks and provider keys, and Open Notebook has no limit on sign-in attempts. Nothing has been started.

Set it to 12 or more characters (the template generates 24) and redeploy."
fi
if ! secret_set OPEN_NOTEBOOK_ENCRYPTION_KEY || [ "${OPEN_NOTEBOOK_ENCRYPTION_KEY:-}" = change-me-to-a-secret-string ] \
   || { [ -z "${OPEN_NOTEBOOK_ENCRYPTION_KEY_FILE:-}" ] && [ "${#OPEN_NOTEBOOK_ENCRYPTION_KEY}" -lt 16 ]; }; then
  hold "Open Notebook needs an encryption key" "OPEN_NOTEBOOK_ENCRYPTION_KEY is empty, shorter than 16 characters or upstream's public example value. Open Notebook encrypts the AI provider keys you save under Manage, Models with it.

Set it to a long random value (the template generates one with \`\${{secret(48)}}\`) and redeploy. Once keys are saved, keep it: with a different key they can't be decrypted and have to be entered again."
fi
missing=""
[ -n "${SURREAL_USER:-}" ] || missing="$missing SURREAL_USER"
[ -n "${SURREAL_PASSWORD:-${SURREAL_PASS:-}}" ] || missing="$missing SURREAL_PASSWORD"
if [ -n "$missing" ]; then
  hold "Open Notebook is missing a database setting" "These variables are empty:$missing

With the bundled database they are \`\${{SurrealDB.SURREAL_USER}}\` and \`\${{SurrealDB.SURREAL_PASS}}\`. Fix them and redeploy."
fi
if [ -n "${API_URL:-}" ] && ! printf '%s' "$API_URL" | grep -Eq '^(/[^[:space:]]*|https?://[^/[:space:]]+[^[:space:]]*)$'; then
  hold "Open Notebook's API_URL is not an address" "API_URL is \`$API_URL\`. The browser sends its API calls there. Leave it unset (the template's default) to use the address the page was opened on, or set a full address such as \`https://notebook.example.com\`.

Fix the variable and redeploy."
fi

# 2. Database.
waited=0
while :; do
  res=$(/app/.venv/bin/python "$R/check.py" 2>&1); rc=$?
  [ $rc -eq 0 ] && break
  detail=$(printf '%s\n' "$res" | sed -n 's/^detail=//p' | tail -n 1)
  [ -n "$detail" ] || detail=$(printf '%s\n' "$res" | tail -n 1)
  case $rc in
    13) hold "Open Notebook's database address is wrong" "SURREAL_URL is \`${SURREAL_URL:-}\`: ${detail}.

With the bundled database it is \`ws://\${{SurrealDB.RAILWAY_PRIVATE_DOMAIN}}:8000/rpc\`. Fix it and redeploy." ;;
    10) show_notice "Open Notebook can't sign in to its database" "SurrealDB refused the user \`${SURREAL_USER}\`: ${detail}

SURREAL_USER and SURREAL_PASSWORD on this service must match the ones the database was first started with. With the bundled database they are \`\${{SurrealDB.SURREAL_USER}}\` and \`\${{SurrealDB.SURREAL_PASS}}\`; SurrealDB keeps its first root password even if its variable changes later. Fix them and redeploy; this page retries every 15 seconds." ;;
    12) if [ "$waited" -ge "$DB_WAIT_SEC" ]; then
          show_notice "Open Notebook is waiting for its database" "SurrealDB at \`${SURREAL_URL}\` hasn't answered for ${waited} seconds (${detail}).

Check that the SurrealDB service is running and that SURREAL_URL is \`ws://\${{SurrealDB.RAILWAY_PRIVATE_DOMAIN}}:8000/rpc\`. Open Notebook starts by itself as soon as the database answers."
        fi ;;
    *)  show_notice "Open Notebook can't use its database" "${detail}

This page retries every 15 seconds." ;;
  esac
  log "database not ready ($rc): $detail"
  sleep 15 & wait $!
  waited=$((waited + 15))
done
log "database ready"

# 3 + 4. Run Open Notebook; if supervisord stops, show why and start it again.
while :; do
  stop_notice
  rm -f /tmp/railway-fatal
  started=$(date +%s)
  /app/scripts/docker-entrypoint.sh /usr/bin/supervisord -c /etc/supervisor/conf.d/supervisord.conf &
  app_pid=$!
  wait "$app_pid"; rc=$?
  app_pid=""
  [ "$stopping" = 1 ] && exit 0
  ran=$(( $(date +%s) - started ))
  what=$(cat /tmp/railway-fatal 2>/dev/null)
  log "Open Notebook stopped after ${ran}s (exit $rc${what:+, $what could not start})"
  show_notice "Open Notebook stopped" "Its ${what:-supervisor} process stopped after ${ran} seconds; the reason is in this service's Deploy Logs. It is started again shortly, once the database answers.

If this keeps happening, check the logs for a database or migration error, and the memory limit of this service."
  if [ "$ran" -ge 120 ]; then delay=5; else delay=30; fi
  sleep "$delay" & wait $!
  until /app/.venv/bin/python "$R/check.py" >/dev/null 2>&1; do
    sleep 15 & wait $!
  done
done
