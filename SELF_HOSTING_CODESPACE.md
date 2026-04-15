# Self-Hosting on GitHub Codespaces

Run Multica self-hosted inside a GitHub Codespace.

## Why Codespaces Need a Different Flow

The standard self-host setup command:

```bash
multica setup self-host
```

works by opening the browser and waiting for a callback to a temporary local HTTP server started by the CLI.

That assumption breaks in GitHub Codespaces:

- The **CLI** runs inside the remote Codespace container
- The **browser** runs on your local machine
- The CLI waits for a callback on `localhost:<random-port>` inside the Codespace, but your browser cannot reach that address directly

Typical symptoms:

- The browser shows **"waiting for connection"**
- The terminal shows **"Waiting for authentication..."**

The workaround is simple: use the browser for the app itself, but use **token-based CLI login** instead of browser-callback CLI login.

## Requirements

- A GitHub Codespace running this repository
- Docker / Docker Compose available in the Codespace
- The `multica` CLI installed
- At least one supported agent CLI on `PATH`, such as:
  - `codex`
  - `claude`
  - `gemini`
  - `opencode`
  - `openclaw`
  - `hermes`

## Quick Start

From the repository root:

```bash
make selfhost
scripts/codespaces-selfhost-login.sh you@example.com
```

The script will:

1. Configure the CLI for the self-hosted server
2. Mint a PAT using the non-production login code `888888`
3. Create a workspace if none exists
4. Log the CLI in non-interactively
5. Start the daemon

Then open the forwarded app URL printed by the script in your browser and log in with:

- **Email:** the same email you passed to the script
- **Code:** `888888`

After login, go to **Settings → Runtimes** and refresh. You should see the Codespace runtime.

## Step-by-Step Setup

If you prefer to run each step manually:

### Step 1 — Start the Self-Hosted Stack

```bash
cd /workspaces/multica
make selfhost
```

This starts:

- PostgreSQL
- Backend API on `localhost:8080`
- Web app on `localhost:3000`

### Step 2 — Open the Web App

Open the forwarded port `3000` in your local browser using the Codespaces Ports UI.

The URL will usually look like:

```text
https://<codespace-name>-3000.app.github.dev
```

Log in with any email and code **`888888`**.

### Step 3 — Create a Workspace

If onboarding appears, create a workspace in the browser before starting the daemon.

### Step 4 — Configure the CLI

Point the CLI at the local API and the forwarded Codespaces web URL:

```bash
multica config set server_url http://localhost:8080
multica config set app_url https://<codespace-name>-3000.app.github.dev
```

### Step 5 — Mint a PAT

Use the fixed non-production code to mint a JWT, then exchange it for a PAT:

```bash
SERVER=http://localhost:8080
EMAIL=you@example.com

curl -s -X POST "$SERVER/auth/send-code" \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL\"}"

JWT=$(curl -s -X POST "$SERVER/auth/verify-code" \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL\",\"code\":\"888888\"}" | jq -r '.token')

PAT=$(curl -s -X POST "$SERVER/api/tokens" \
  -H "Authorization: Bearer $JWT" \
  -H "Content-Type: application/json" \
  -d '{"name":"codespace","expires_in_days":90}' | jq -r '.token')
```

### Step 6 — Log the CLI In

```bash
multica login --token
```

Paste the `mul_...` token from the previous step.

### Step 7 — Verify Workspaces

```bash
multica workspace list
```

If no workspaces appear, make sure you used the same email in both:

- the browser login
- the PAT minting step

### Step 8 — Start the Daemon

```bash
multica daemon start
```

To inspect the daemon directly:

```bash
multica daemon status
multica daemon logs -f
```

If startup fails, run:

```bash
multica daemon start --foreground
```

## Helper Script

This repository includes a helper script for the Codespaces flow:

```bash
scripts/codespaces-selfhost-login.sh <email> [workspace-name]
```

Examples:

```bash
scripts/codespaces-selfhost-login.sh you@example.com
scripts/codespaces-selfhost-login.sh you@example.com "My Workspace"
```

It automatically:

- configures `server_url`
- configures `app_url`
- mints a PAT
- creates a workspace if needed
- logs the CLI in
- starts the daemon

## Using the App After Setup

You still use the Multica web app normally in your browser through the forwarded Codespaces URL.

The only thing that changes in Codespaces is the CLI authentication method:

- **Web app login:** still browser-based
- **CLI login:** use token auth instead of the callback-based `multica setup self-host` flow

## Troubleshooting

### Browser says "waiting for connection"

Cause: the browser is trying to call back to a temporary local port inside the Codespace. Use the token-based flow in this guide instead of `multica setup self-host`.

### Terminal says "Waiting for authentication..."

Cause: same issue as above. The CLI callback server is not reachable from your local browser.

### No runtime appears in Settings → Runtimes

Check:

- the daemon is running: `multica daemon status`
- at least one supported agent CLI is on `PATH`
- the browser login email and CLI token email match

### Daemon fails to start

Run:

```bash
multica daemon start --foreground
```

and inspect the error directly.

## Future Improvement

The proper long-term fix for Codespaces and other remote environments is a device-style or polling-based CLI auth flow, rather than a localhost callback flow.

Until then, token-based CLI login is the recommended workaround for GitHub Codespaces.
