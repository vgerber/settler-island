# Web deployment at vgerber.io/games/settlers-island

User request 2026-12-03: deploy the web version so the game and its API are reachable at
`https://vgerber.io/games/settlers-island/` (a path on the main domain, no subdomain). Sign-in is Keycloak only,
with the existing `vgerber` realm on `https://auth.vgerber.io`; no guests in this deployment.

## Today (facts from 2026-12-03)
- Pi nginx has no server block and no certificate for bare `vgerber.io`; it falls into the catch-all (TLS rejected).
  DNS `vgerber.io` already points at the WAN IP. WebSocket proxy headers exist only in the photos vhost.
- NAS port band 5555-5570 is full; next free 5571. The DSM firewall lets the pi reach only 5555-5569: the user
  must widen that rule for any new port.
- Keycloak 26.8 at `https://auth.vgerber.io`, realm `vgerber` (issuer `https://auth.vgerber.io/realms/vgerber`),
  PKCE S256 supported. No realm export in any repo; clients are created through the Admin API (paddlemate's
  `keycloak/setup-keycloak.sh` and `paddlemate-web-client.json` are the template).
- Paddlemate deploys by `docker build`, `docker save | ssh nas docker load`, rsync of compose and `.env`, then
  `docker-compose up -d`; the static frontend runs in an nginx:alpine container.
- The server: absolute routes under `/api/v1`, no static serving, guests always on, Keycloak checks `iss`, `aud`,
  RS256 and `kid`; `/metrics` is public unless `SETTLER_METRICS_BIND` is set; no Dockerfile.
- The client: on the web the server is `window.location.origin` (the path is lost); login is guest only; no OIDC.

## Target
```
browser ──https──> pi nginx, server vgerber.io (new cert)
                    /games/settlers-island/        -> NAS :5572  nginx:alpine with the Godot web export
                    /games/settlers-island/api/    -> NAS :5571/api/  (prefix stripped, WebSocket upgrade,
                                                      long read timeout, X-Forwarded-For)
                    everything else                -> 404
NAS stack settlers-island: settlers-island-db (Postgres 17, internal only), settlers-island-server (:5571),
                           settlers-island-web (:5572); metrics on an internal port for Prometheus.
```

## Interfaces (wave 1 fixes them)
- Server env `SETTLER_GUESTS` (`true` by default for development, `false` in the deployment): when false the guest
  route answers 404 and `Authenticate` refuses guest tokens (`ErrorCode`), so only Keycloak tokens play.
- Server: Keycloak audience is a dedicated `settlers-island` (an audience mapper on the new client), not the
  realm-wide `account`, so tokens issued for other apps of the realm are refused.
- Client (web): the server base is `location.origin + location.pathname` without `index.html`, so it works under any
  path; `?server=` still overrides. A new `KeycloakLogin` (`scripts/net/keycloak_login.gd`): authorization code flow
  with PKCE S256 through `JavaScriptBridge` (redirect to the realm, back to the game URL, code exchanged at the token
  endpoint, URL cleaned with `history.replaceState`), refresh token kept in `sessionStorage`, a fresh access token
  on every (re)connect. The connect screen shows "Sign in" when the server says guests are off (from `/api/v1/health`
  or a new `/api/v1/config` returning `{guests, keycloak: {issuer, client_id}}`), else today's guest form.
- Client config comes from the server (`/api/v1/config`), so the web build holds no environment values.
- `Dockerfile` (multi-stage, release profile, non-root, `SQLX_OFFLINE=true`), `[profile.release]` in `Cargo.toml`.
- `deploy/settlers-island/`: `docker-compose.yml`, `deploy.sh` (build, save/load over ssh, rsync, predeploy backup,
  up), `backup.sh`/`restore.sh`, `nginx.conf` for the web container (wasm mime type, cache headers, security headers,
  CSP allowing `connect-src` to the API and `auth.vgerber.io`), `.env.example`, `deploy.env.example`; `pi-nginx.conf`
  snippet for the `vgerber.io` server block; `keycloak/settlers-island-web-client.json` and a setup script for the
  `vgerber` realm (redirect `https://vgerber.io/games/settlers-island/*`, web origin `https://vgerber.io`).

## Waves
1. In parallel, file-disjoint: **A server** (guest switch, `/api/v1/config`, audience setting, Dockerfile, release
   profile; most capable model) and **B client** (base path, Keycloak login in the web build, connect screen; it uses
   A's `/api/v1/config` shape fixed above).
2. **Deploy files** (one agent): `deploy/settlers-island/`, Keycloak client JSON and setup script, pi snippet, docs
   (`doc/deployment.md`), a local dry run of the compose stack behind a local nginx with the prefix.
3. **Go live** (lead with the user): the user widens the DSM firewall rule to 5571-5572 and creates the Keycloak
   client (or gives the go-ahead for the setup script); the lead claims the ports in node-setup `nas1/services.md`,
   deploys the stack, adds the pi server block and runs `certbot --nginx -d vgerber.io` (backup, `nginx -t`, reload),
   adds the backup line and the ContainerMissing entries, and updates the shared notes.

## Acceptance
- `https://vgerber.io/games/settlers-island/` loads the game; "Sign in" goes to the `vgerber` realm and back; the
  signed-in player creates a lobby, plays against bots and survives a reload (fresh token on reconnect).
- A guest session request and a guest token are refused in the deployment; a token of another client of the realm
  is refused (audience).
- `/metrics` is not reachable from outside; the API answers only under the prefix; WebSocket works through the pi.
- Game state survives a container restart (Postgres volume); the nightly backup dumps the database; Prometheus
  alerts when a container is missing.
- Full gate green (`tools/check.sh db`), Godot tests green, the web build checked in a browser against the deployment.
