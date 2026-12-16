#!/bin/sh
# Exit 0 only when every published RustDesk port is bound to 0.0.0.0.
set -eu
cd "$(dirname "$0")/.."

if [ "$(id -u)" -ne 0 ]; then
  exec sudo "$0" "$@"
fi

fail=0
check() {
  service="$1"
  port="$2"
  proto="${3:-tcp}"
  binding="$(docker compose --profile relay port --protocol "$proto" "$service" "$port" 2>/dev/null || true)"
  case "$binding" in
    0.0.0.0:*)
      echo "ok $service $port/$proto -> $binding"
      ;;
    *)
      echo "NOT LOCAL $service $port/$proto -> ${binding:-missing}" >&2
      fail=1
      ;;
  esac
}

check hbbs 21115 tcp
check hbbs 21116 tcp
check hbbs 21116 udp
check hbbr 21117 tcp
check activation 8443 tcp

if [ "$fail" -ne 0 ]; then
  exit 1
fi
