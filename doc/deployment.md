# Deployment at vgerber.io/games/settlers-island

## In plain words

The game runs on the NAS as three containers, started from one folder (`<NAS_ROOT>/settlers-island/`):

- `settlers-island-db`: the Postgres database (games and account links). Nothing outside the stack can reach it.
- `settlers-island-server`: the game server, on NAS port 5571.
- `settlers-island-web`: a small nginx that serves the Godot web export, on NAS port 5572.

Players open `https://vgerber.io/games/settlers-island/`. The pi (the reverse proxy) terminates TLS, removes the
`/games/settlers-island` prefix and forwards the page to port 5572 and `/games/settlers-island/api/` (REST and the
WebSocket) to port 5571. Everything else on `vgerber.io` answers 404. Players sign in through the `vgerber` Keycloak
realm; there are no guests in this deployment.

Everything for it lives in `deploy/settlers-island/`. Nothing there touches the NAS except `deploy.sh`.

## First deploy

1. Keycloak: the client `settlers-island-web` must exist in realm `vgerber` (see "Keycloak client" below).
2. DSM firewall: let the pi (192.168.178.23) reach NAS ports 5571-5572 (the rule covers 5555-5569 today).
3. Locally: `cp deploy/settlers-island/deploy.env.example deploy/settlers-island/deploy.env` and
   `cp deploy/settlers-island/.env.example deploy/settlers-island/.env`; fill both in (`POSTGRES_PASSWORD` with
   `openssl rand -hex 24`). Neither file is committed.
4. Preview: `bash deploy/settlers-island/deploy.sh -n` prints every step and changes nothing.
5. `bash deploy/settlers-island/deploy.sh`. It needs the Godot 4.7.2 web export templates (`tools/web_build.sh`).
6. On the pi: add `deploy/settlers-island/pi-nginx.conf` (see "Pi block and certificate").
7. Add the nightly backup in DSM Task Scheduler: `bash <NAS_ROOT>/settlers-island/backup.sh`, and add the three
   container names to the Prometheus ContainerMissing list.

## Redeploy

Run `bash deploy/settlers-island/deploy.sh` again. It builds the image and the export, copies the files, takes a
`predeploy` backup, loads the image and recreates the containers. The database volume is untouched; games running at
that moment continue from the Postgres action log once the server is back (players reconnect on their own).

## Backup and restore

`backup.sh` (on the NAS) writes `backups/nightly/settlers-island-<stamp>-<label>.dump` with `pg_dump -Fc`, checks it
with `pg_restore --list`, and keeps the newest 14 (`KEEP`). Hyper Backup copies `backups/` off the volume.

Restore: `ssh <nas> "bash <NAS_ROOT>/settlers-island/restore.sh backups/nightly/<file>.dump"`. It stops the server,
drops and recreates the database, restores the dump and starts the server again.

## Rollback

The previous image is not kept under its own tag. To roll back, check out the earlier commit and run `deploy.sh`
again; the predeploy dump taken before the bad deploy is the way back for data (`restore.sh`). Migrations only move
forward, so restore the dump when going back across a migration.

## Pi block and certificate

`deploy/settlers-island/pi-nginx.conf` holds both `server` blocks for `vgerber.io`. `vgerber.io` has no certificate
yet, so on the pi: back up `/etc/nginx/sites-enabled/reverse-proxy`, append the port 80 block alone, `nginx -t`,
reload, run `sudo certbot --nginx -d vgerber.io`, then add the 443 block (certbot may have written one; keep a single
copy), `nginx -t` and reload. The file is a real file, not a symlink.

## Keycloak client

`deploy/settlers-island/keycloak/settlers-island-web-client.json` documents the client: public, authorization code with
PKCE S256, redirects `https://vgerber.io/games/settlers-island/*` (web) and `http://127.0.0.1/callback` (desktop
builds; Keycloak matches a loopback redirect registered without a port on any port, RFC 8252), web origin
`https://vgerber.io`, and an audience
mapper that puts `settlers-island` into the access token (the server accepts only that audience, so tokens of other
apps in the realm are refused). `keycloak/setup-settlers-island-client.sh` creates or updates it through the Admin
API and asks for the admin password; it changes nothing else in the realm.

## Internals

- **Prefix stripping:** the pi strips `/games/settlers-island` for both locations (`proxy_pass` with a URI), so the
  web container serves at `/` and the server keeps its absolute `/api/v1/...` routes. The Godot export loads
  `index.js`, `index.wasm` and `index.pck` by relative name, and the client derives the server base from the page URL.
- **Ports:** `SERVER_PORT` and `WEB_PORT` in `.env` (default 5571 and 5572). 5571 and 5572 must be claimed in
  node-setup `nas1/services.md`.
- **Metrics:** the server serves `/metrics` only on `0.0.0.0:9253` inside the stack network
  (`settlers-island-backend`), which is not published. With a separate metrics listener the game port answers
  `/metrics` with 404, and the pi blocks it too. Prometheus has to join the network to scrape
  `settlers-island-server:9253`.
- **Client address:** the pi sets `X-Forwarded-For` to the peer address; the server trusts it from 192.168.178.23
  only (`SETTLER_TRUST_FORWARDED_FOR`, `SETTLER_TRUSTED_PROXIES`), which feeds the per-address connection and rate
  limits.
- **WebSocket:** the pi sends `Connection: upgrade` with `Upgrade: $http_upgrade` and a one hour read timeout; the
  server answers plain requests the same way. The database healthcheck gates the server start (`depends_on`).
- **Web container:** `nginx.conf` serves `application/wasm` (nginx's default types), gzips wasm, pck and js, revalidates
  every file by etag (`Cache-Control: no-cache`; a redeploy replaces files in place and the export has no content
  hash), and sets security headers at server level. The CSP needs `'unsafe-inline'` (the export's inline start
  script embeds file sizes, so no stable hash), `'unsafe-eval'` (`JavaScriptBridge.eval` in the client) and
  `'wasm-unsafe-eval'`; `connect-src` allows the same origin, `wss://vgerber.io` and `https://auth.vgerber.io`.
- **Verified locally (2026-12-03):** the stack plus a plain-http nginx mimicking the pi blocks on a local port:
  page, wasm mime type, gzip and 304, `/api/v1/health`, `/api/v1/config`, WebSocket upgrade (101) and the 404s for
  `/metrics`, `/api/metrics` and `/`. Not verified: TLS, the DSM firewall, Keycloak sign-in.

## Builds and releases

`.github/workflows/build.yml` runs on every push to `main`, on tags `v*` and by hand. It downloads Godot 4.7.2 and its
export templates (SHA-512 pinned in the workflow, cached), imports the project and exports four builds, each uploaded
as an artifact zip: `linux` (x86_64), `windows` (x86_64), `macos` (universal) and `web`. Desktop builds embed the pack
in the executable; the export presets are in `game/export_presets.cfg`, output under `.build/<platform>/`.

- **macOS** is ad-hoc signed only, no Apple developer account and no notarization. Gatekeeper blocks the app on the
  first start: unzip, then right-click the app and choose Open (or clear the quarantine flag with
  `xattr -dr com.apple.quarantine <app>`). Windows may show a SmartScreen warning for the same reason.
- **Images** go to `ghcr.io/vgerber/settlers-island-server` (`server/Dockerfile`, context `server/`) and `ghcr.io/vgerber/settlers-island-web`
  (`deploy/settlers-island/web.Dockerfile`: nginx with `nginx.conf` and the web export baked in), tagged `main`,
  `sha-<short>` and, for a release, `1.2.3`, `1.2` and `latest`. Build the web image locally from an export with
  `tools/web_build.sh --no-serve`, then
  `docker build -f deploy/settlers-island/web.Dockerfile --build-context export=.build/web -t settlers-island-web .`.
- **Release:** merge the release-please pull request ("Release vX.Y.Z"); `.github/workflows/release.yml` tags the
  version, creates the GitHub Release and calls `build.yml` for the tag, which attaches the four zips, both image
  tarballs and `SHA256SUMS`. The README's "Releases" section has the details.

The NAS deployment still uses `deploy.sh` with a locally built export and image; switching the compose file to the
two ghcr images would remove the local build from a deploy.
