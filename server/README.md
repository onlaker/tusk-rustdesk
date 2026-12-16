# Tuskdesk protected rustdesk-server

Fork of rustdesk-server **1.1.16** (commit `73523b31cfd25d77dee862e6fc9f5e1fb5e485ef`) plus `libs/hbb_common` from that tag.

This tree is the Corresponding Source for the hbbs, hbbr, and activation binaries built by `server/Dockerfile`.

## What changed

- Stock rendezvous and relay frames are rejected. A client must complete a challenge-response with its install key.
- Device registry is SQLite at `devices.sqlite` in the process working directory (`./data` on the VPS). Hub Postgres is not used.
- hbbr accepts a relay only with a short-lived grant minted by hbbs for that install key and session UUID.
- Revoking a device refuses new registration and new relay, and hbbr drops an open relay for that install key.
- `tuskdesk-auth` serves HTTPS activation and is the operator CLI. Codes are `openssl`-equivalent 64 random bytes as hex, one-time, 8 hour TTL. Role comes from the code.

## Secrets that stay off git

- `data/id_ed25519`
- `data/grant_ed25519`
- `data/devices.sqlite` (contains code hashes and device records)
- `data/tls/key.pem`
- unused activation codes

## Build and test

```sh
cd server
python3 -c "import sqlite3, pathlib; db = sqlite3.connect('db_v2.sqlite3'); db.executescript(pathlib.Path('schema.sql').read_text()); db.close()"
DATABASE_URL=sqlite://db_v2.sqlite3 cargo test --lib --bin tuskdesk-auth --bin hbbs --bin hbbr
```

`db_v2.sqlite3` is the upstream sqlx compile fixture. It is not the live device registry.
