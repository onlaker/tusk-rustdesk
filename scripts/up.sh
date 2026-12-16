#!/bin/sh
# Build the protected stack, wait for the server key, then start relay and activation.
# Does not print private keys, unused activation codes, or the grant signing key.
set -eu
cd "$(dirname "$0")/.."

if [ "$(id -u)" -ne 0 ]; then
  exec sudo "$0" "$@"
fi

mkdir -p data/tls
if [ ! -s data/tls/cert.pem ] || [ ! -s data/tls/key.pem ]; then
  if [ -n "${TUSKDESK_TLS_CERT:-}" ] && [ -n "${TUSKDESK_TLS_KEY:-}" ]; then
    cp "$TUSKDESK_TLS_CERT" data/tls/cert.pem
    cp "$TUSKDESK_TLS_KEY" data/tls/key.pem
  else
    echo "No TLS certificate yet. Writing a self-signed certificate for the activation API."
    echo "Prefer a Let's Encrypt certificate: set TUSKDESK_TLS_CERT and TUSKDESK_TLS_KEY before this script."
    openssl req -x509 -newkey rsa:2048 -sha256 -days 825 -nodes \
      -keyout data/tls/key.pem -out data/tls/cert.pem \
      -subj "/CN=tuskdesk-activation" >/dev/null 2>&1
  fi
  chmod 600 data/tls/key.pem
fi

docker compose build
docker compose up -d hbbs

i=0
while [ ! -s data/id_ed25519.pub ]; do
  i=$((i + 1))
  if [ "$i" -gt 60 ]; then
    echo "hbbs did not write data/id_ed25519.pub within 60s." >&2
    docker compose logs --tail=50 hbbs >&2 || true
    exit 1
  fi
  sleep 1
done

docker compose --profile relay up -d

echo
echo "Public key (clients get this line; the private key stays in data/):"
cat data/id_ed25519.pub
echo
echo "Activation certificate SHA-256 (pack this only when the certificate is self-signed):"
openssl x509 -in data/tls/cert.pem -outform DER | openssl dgst -sha256 | awk '{print $2}'
echo
echo "Published on 0.0.0.0: TCP 21115, TCP 21116, UDP 21116, TCP 21117, TCP 8443."
echo "Issue a code on the VPS with:"
echo "  docker compose --profile relay exec activation tuskdesk-auth issue --role customer --label SITE"
docker compose --profile relay ps
