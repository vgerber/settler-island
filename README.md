# Settler Island

A multiplayer hex-board settlement and trading game for 3 or 4 players, with bots, a 3D table client made in Godot
and an authoritative Rust server.

[![Settler Island gameplay: setup, dice rolls, trades and building against three bots](doc/media/gameplay.webp)](doc/media/gameplay.mp4)

The preview loops a few seconds; the [full clip](doc/media/gameplay.mp4) shows a lobby, setup and the first turns
against three bots.

## What you get

- **Play in the browser** at <https://vgerber.io/games/settlers-island/> (sign in with an account; bots can fill open seats).
- **Desktop builds** for Windows, Linux and macOS on the [Releases page](https://github.com/vgerber/settler-island/releases).
  Builds are attached to every release (see [Releases](#releases)); every push to `main` also exports all platforms
  as workflow artifacts.
- **Self-hosting**: the same workflow publishes two container images, `ghcr.io/vgerber/settlers-island-server` (the
  game server, port 8253) and `ghcr.io/vgerber/settlers-island-web` (nginx with the web export). The production stack
  is in [`deploy/settlers-island/`](deploy/settlers-island/): a `docker-compose.yml` with Postgres, the server and the
  web container (it runs the image tagged `settlers-island-server`, which `deploy.sh` builds and loads; retag the
  ghcr image to use that instead), `.env.example` for the settings, `backup.sh`, `restore.sh` and the reverse proxy
  block. [doc/deployment.md](doc/deployment.md) walks through it. The root [`docker-compose.yml`](docker-compose.yml)
  is for development only (Postgres on 127.0.0.1:6436 and an optional local Keycloak).

## Features

- **Rules engine** (`settler_island_game`): setup placement, dice and resource production, building, the robber,
  development cards, trading, longest road and largest army. Pure logic, deterministic from a seed plus the action log.
- **Bots** (`settler_island_bot`): a random and a heuristic strategy. A bot sees only its player view and picks from the
  legal actions. A bot also stands in for a player who leaves a running game.
- **Lobbies**: 3 or 4 seats, optional password, bots in open seats, 3 to 15 points to win, one lobby per user.
- **Guests and Keycloak**: guests get a server-signed session token (`POST /api/v1/sessions/guest`); Keycloak
  accounts authenticate with an access token and can claim a guest identity (`POST /api/v1/sessions/upgrade`). Both map
  to one user id. The session routes are rate limited per client address. `SETTLER_GUESTS=false` turns guests off
  (accounts only); `GET /api/v1/config` tells clients which sign-ins the server accepts.
- **Persistence**: every action is written to Postgres before its events are sent; games survive a restart and a
  returning player is told which lobby holds their game (`Welcome.running_lobby`). Games without a connected human for
  a week are closed.
- **Operations**: `GET /api/v1/health`, Prometheus metrics at `GET /metrics`, configuration from the environment, JSON
  logs on request.
- **Generated Godot client**: GDScript types and a `SiClient` node generated from the protocol types (`game/settler_island_api/`).

## Repository layout

| Path | Content |
|---|---|
| `game/` | The Godot 4.7 client project, with the generated protocol client in `game/settler_island_api/` and helper scripts in `game/tools/` |
| `game_tests/` | Godot test scripts (UI playtest, networking, HUD and board tests), run headless by the Rust test suite |
| `server/` | The Rust workspace (`Cargo.toml`, `rust-toolchain.toml`, `deny.toml`, `.sqlx`, `Dockerfile`) |
| `server/settler_island_game` | Rules engine, pure logic |
| `server/settler_island_bot` | Bot strategies |
| `server/settler_island_protocol` | Message and id types shared by server and client generator |
| `server/settler_island_server` | WebSocket and HTTP server, lobbies, persistence, metrics |
| `server/settler_island_client_generator` | Generates `game/schema.json` and `game/settler_island_api/` |
| `deploy/` | The production stack (compose file, web image, deploy, backup and restore scripts) |
| `doc/` | Deployment guide, status and roadmap, plans, reviews, media |
| `tools/` | Gate (`check.sh`), web export (`web_build.sh`), worktree and test helpers |
| `keycloak/` | Local realm import |

## Build, run and test

- Server: see "Run the server locally" below; it needs only `SETTLER_SESSION_SECRET` to run with guests and games in memory.
- Client: open `game/` in Godot 4.7.2, or run `godot --path game` and connect to `http://127.0.0.1:8253`.
- Web export: `tools/web_build.sh` exports to `.build/web/` and serves it on port 8260.
- Gate: `tools/check.sh` runs format, clippy with `-D warnings`, `cargo deny check` and `cargo test --workspace`
  (including the headless Godot tests); `tools/check.sh db` adds the Postgres-backed tests.

## Run the server locally

```sh
docker compose up -d db                                   # Postgres on 127.0.0.1:6436
cp .env.example .env                                      # every setting is documented; sets SQLX_OFFLINE=true
set -a && . ./.env && set +a
cd server                                                 # the Rust workspace
cargo run -p settler_island_server                        # listens on 127.0.0.1:8253
```

Without `DATABASE_URL` the server keeps games in memory only. For accounts, start the local Keycloak with
`docker compose --profile auth up -d keycloak` and set the `SETTLER_KEYCLOAK_*` variables (see `.env.example`).

Endpoints: WebSocket `/api/v1/ws`, `GET /api/v1/health`, `GET /api/v1/config`, `GET /metrics`,
`POST /api/v1/sessions/guest`, `POST /api/v1/sessions/upgrade`.

Container image: `docker build -t settlers-island-server server` builds the release server; it listens on `0.0.0.0:8253`
as a non-root user and reads the same environment.

## Tests

From `server/`:

```sh
cargo test --workspace
```

Postgres tests skip unless `SETTLER_TEST_DATABASE_URL` points at a server (each test creates its own database):

```sh
SETTLER_TEST_DATABASE_URL=postgres://settler:settler@127.0.0.1:6436/settler_island cargo test --workspace
```

Queries are checked at compile time against `server/.sqlx`. `.env` (copied from `.env.example`) sets `SQLX_OFFLINE=true`, which
sqlx reads at compile time, so every `cargo` command builds with the database stopped. Without a `.env`, export
`SQLX_OFFLINE=true` first. Refresh the data after changing a query with the database running and
`cargo sqlx prepare --workspace` (install with `cargo install sqlx-cli --version 0.8.6 --locked`). New migrations go in
`server/settler_island_server/migrations` (`cargo sqlx migrate add <name> --source settler_island_server/migrations`).
CI runs format, clippy, `cargo sqlx prepare --workspace --check` and the tests, with and without Postgres (`.github/workflows/ci.yml`).

## Client generator

```sh
cargo run -p settler_island_client_generator            # rewrite game/schema.json and game/settler_island_api/
cargo run -p settler_island_client_generator -- --check # fail when they are stale
```

Protocol changes land in `settler_island_protocol`; regenerate and commit `game/schema.json` and `game/settler_island_api/`
together with them. Usage and the type mapping are in [game/README.md](game/README.md).

## Releases

Releases are cut by [release-please](https://github.com/googleapis/release-please) from the conventional commit subjects
on `main` ([`.github/workflows/release.yml`](.github/workflows/release.yml)):

1. Every push to `main` updates an open "Release vX.Y.Z" pull request with the next version and `CHANGELOG.md`. Before
   1.0, `feat` bumps the minor version and `fix` (and the other types) the patch version; a breaking change (`feat!:`)
   also bumps only the minor version.
2. Merging it writes the version to `version.txt`, `server/Cargo.toml` (`[workspace.package]`), `server/Cargo.lock` and
   `game/project.godot` (`config/version`), tags `vX.Y.Z` and creates the GitHub Release with the changelog.
3. The same run calls [`.github/workflows/build.yml`](.github/workflows/build.yml) for the tag, which attaches
   `settler-island-X.Y.Z-{linux-x86_64,windows-x86_64,macos-universal,web}.zip`, the image tarballs
   `settlers-island-{server,web}-X.Y.Z-image.tar.gz` (`docker load < file`) and `SHA256SUMS`, and pushes
   `ghcr.io/vgerber/settlers-island-server` and `ghcr.io/vgerber/settlers-island-web` tagged `X.Y.Z`, `X.Y` and `latest`.

A tag pushed by hand (`git push origin vX.Y.Z`) runs the same build and creates the release if none exists; a failed
release build is rerun with "Run workflow" on the Build workflow and the tag as input. Release-please config:
`release-please-config.json` and `.release-please-manifest.json`; never edit the version lines by hand.

## Documentation

| Document | Content |
|---|---|
| [doc/deployment.md](doc/deployment.md) | Web deployment at vgerber.io/games/settlers-island: stack, deploy, backup, pi block, Keycloak client |
| [doc/state-analysis.md](doc/state-analysis.md) | Status, gaps and roadmap |
