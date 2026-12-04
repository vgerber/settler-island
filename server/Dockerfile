# The Settler Island server, built from the Rust workspace: docker build -t settlers-island-server server
# Configuration comes from the environment (.env.example); the image only fixes the listen address.

FROM rust:1-slim-trixie AS build
WORKDIR /source
# rustup installs the toolchain rust-toolchain.toml pins, the one the gate and CI use.
COPY rust-toolchain.toml ./
RUN rustup toolchain install
COPY . .
# Queries are checked against the committed .sqlx data; the build needs no database.
ENV SQLX_OFFLINE=true
RUN cargo build --release --locked -p settler_island_server \
    && cp target/release/settler_island_server /settler_island_server

FROM debian:trixie-slim
RUN apt-get update \
    && apt-get install --yes --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --system --uid 10001 --no-create-home --shell /usr/sbin/nologin settler
COPY --from=build /settler_island_server /usr/local/bin/settler_island_server
USER settler
ENV SETTLER_BIND=0.0.0.0:8253
EXPOSE 8253
# Slim Debian has no curl; bash's /dev/tcp asks the health route on the default port.
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
    CMD ["bash", "-c", "exec 3<>/dev/tcp/127.0.0.1/8253 && printf 'GET /api/v1/health HTTP/1.0\\r\\n\\r\\n' >&3 && grep -q '\"status\":\"ok\"' <&3"]
CMD ["settler_island_server"]
