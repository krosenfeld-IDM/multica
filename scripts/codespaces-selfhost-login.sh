#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  scripts/codespaces-selfhost-login.sh <email> [workspace-name]

What it does:
  1. Configures the Multica CLI for the local self-host server
  2. Mints a PAT using the non-production code 888888
  3. Creates a workspace if the user has none
  4. Logs the CLI in non-interactively
  5. Starts the daemon

Examples:
  scripts/codespaces-selfhost-login.sh you@example.com
  scripts/codespaces-selfhost-login.sh you@example.com "My Workspace"

Overrides:
  SERVER_URL=http://localhost:8080
  APP_URL=https://<codespace>-3000.app.github.dev
EOF
}

info() {
  printf '[multica] %s\n' "$*"
}

fail() {
  printf '[multica] error: %s\n' "$*" >&2
  exit 1
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || fail "missing required command: $1"
}

slugify() {
  printf '%s' "$1" \
    | tr '[:upper:]' '[:lower:]' \
    | sed 's/[^a-z0-9]/-/g; s/-\{2,\}/-/g; s/^-//; s/-$//'
}

json_api() {
  local method=$1
  local url=$2
  local token=${3:-}
  local data=${4:-}

  if [[ -n "$token" ]]; then
    if [[ -n "$data" ]]; then
      curl -fsS -X "$method" "$url" \
        -H "Authorization: Bearer $token" \
        -H "Content-Type: application/json" \
        -d "$data"
    else
      curl -fsS -X "$method" "$url" \
        -H "Authorization: Bearer $token"
    fi
  else
    if [[ -n "$data" ]]; then
      curl -fsS -X "$method" "$url" \
        -H "Content-Type: application/json" \
        -d "$data"
    else
      curl -fsS -X "$method" "$url"
    fi
  fi
}

EMAIL=${1:-}
WORKSPACE_NAME=${2:-}

if [[ -z "$EMAIL" || "$EMAIL" == "-h" || "$EMAIL" == "--help" ]]; then
  usage
  exit 0
fi

require_cmd multica
require_cmd curl
require_cmd jq

SERVER_URL=${SERVER_URL:-http://localhost:8080}

if [[ -n "${APP_URL:-}" ]]; then
  APP_URL=$APP_URL
elif [[ "${CODESPACES:-}" == "true" && -n "${CODESPACE_NAME:-}" && -n "${GITHUB_CODESPACES_PORT_FORWARDING_DOMAIN:-}" ]]; then
  APP_URL="https://${CODESPACE_NAME}-3000.${GITHUB_CODESPACES_PORT_FORWARDING_DOMAIN}"
else
  APP_URL="http://localhost:3000"
fi

info "Configuring CLI"
multica config set server_url "$SERVER_URL" >/dev/null
multica config set app_url "$APP_URL" >/dev/null

info "Requesting verification code for $EMAIL"
json_api POST "$SERVER_URL/auth/send-code" "" "{\"email\":\"$EMAIL\"}" >/dev/null

info "Exchanging verification code 888888 for a JWT"
JWT=$(json_api POST "$SERVER_URL/auth/verify-code" "" "{\"email\":\"$EMAIL\",\"code\":\"888888\"}" | jq -r '.token')
[[ -n "$JWT" && "$JWT" != "null" ]] || fail "failed to mint JWT"

info "Creating a PAT"
PAT=$(json_api POST "$SERVER_URL/api/tokens" "$JWT" '{"name":"codespace","expires_in_days":90}' | jq -r '.token')
[[ -n "$PAT" && "$PAT" != "null" ]] || fail "failed to mint PAT"

WORKSPACE_COUNT=$(json_api GET "$SERVER_URL/api/workspaces" "$PAT" | jq 'length')
if [[ "$WORKSPACE_COUNT" -eq 0 ]]; then
  if [[ -z "$WORKSPACE_NAME" ]]; then
    WORKSPACE_NAME="Codespace"
  fi
  WORKSPACE_SLUG=$(slugify "$WORKSPACE_NAME")
  [[ -n "$WORKSPACE_SLUG" ]] || WORKSPACE_SLUG="codespace"

  info "No workspaces found; creating \"$WORKSPACE_NAME\""
  json_api POST "$SERVER_URL/api/workspaces" "$PAT" "{\"name\":\"$WORKSPACE_NAME\",\"slug\":\"$WORKSPACE_SLUG\"}" >/dev/null
fi

info "Saving PAT into the CLI config"
printf '%s\n' "$PAT" | multica login --token >/dev/null

info "Visible workspaces:"
multica workspace list

DAEMON_STATUS=$(multica daemon status --output json | jq -r '.status // "stopped"')
if [[ "$DAEMON_STATUS" == "running" ]]; then
  info "Daemon is already running"
else
  info "Starting daemon"
  multica daemon start >/dev/null
fi

DAEMON_STATUS=$(multica daemon status --output json | jq -r '.status // "stopped"')
if [[ "$DAEMON_STATUS" != "running" ]]; then
  fail "daemon did not start cleanly; run 'multica daemon start --foreground' or 'multica daemon logs -f'"
fi

info "Daemon status:"
multica daemon status

cat <<EOF

Open the app in your browser:
  $APP_URL

Then log in with:
  email: $EMAIL
  code:  888888

After login, open Settings -> Runtimes and refresh.
EOF
