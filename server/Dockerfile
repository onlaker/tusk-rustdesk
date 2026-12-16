# Build the Tuskdesk rustdesk-server 1.1.16 fork.
# Live secrets are not copied into the image; they live on the data volume.
FROM rust:1.83-bookworm AS build
RUN apt-get update && apt-get install -y --no-install-recommends libsodium-dev pkg-config sqlite3 && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY . .
ENV DATABASE_URL=sqlite://db_v2.sqlite3
RUN sqlite3 db_v2.sqlite3 < schema.sql
RUN cargo build --release --bin hbbs --bin hbbr --bin tuskdesk-auth

FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates libsodium23 openssl && rm -rf /var/lib/apt/lists/*
COPY --from=build /src/target/release/hbbs /usr/bin/hbbs
COPY --from=build /src/target/release/hbbr /usr/bin/hbbr
COPY --from=build /src/target/release/tuskdesk-auth /usr/bin/tuskdesk-auth
WORKDIR /root
EXPOSE 21115 21116 21116/udp 21117 8443
