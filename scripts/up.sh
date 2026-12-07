#!/bin/sh
# Start hbbs, wait until it writes the key, then start hbbr.
# PlanetaHost approved the closed relay on 2026-12-07.
set -eu
cd "$(dirname "$0")/.."

if [ "$(id -u)" -ne 0 ]; then
  exec sudo "$0" "$@"
fi

docker compose up -d hbbs

i=0
while [ ! -s data/id_ed25519.pub ]; do
  i=$((i + 1))
  if [ "$i" -gt 30 ]; then
    echo "hbbs did not write data/id_ed25519.pub within 30s." >&2
    docker compose logs --tail=50 hbbs >&2 || true
    exit 1
  fi
  sleep 1
done

# hbbr loads the key hbbs just wrote. It is behind the relay profile so a
# plain "docker compose up" cannot start it on an empty data directory.
docker compose --profile relay up -d

echo
echo "Public key (this is what clients get; the private key stays in data/):"
cat data/id_ed25519.pub
echo
echo "Published on 0.0.0.0: TCP 21115, TCP 21116, UDP 21116, TCP 21117."
docker compose --profile relay ps
