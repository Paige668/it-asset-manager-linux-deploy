#!/usr/bin/env bash
set -euo pipefail

check() {
  local name=$1 url=$2
  if curl -fsS -o /dev/null --max-time 5 \
      --resolve assets.test:443:127.0.0.1 \
      --cacert /etc/nginx/tls/rootCA.pem "$url"; then
    echo "OK   $name"
  else
    echo "FAIL $name ($url)" >&2
    return 1
  fi
}

status=0
check api https://assets.test/api/assets || status=1   # reads from the database, so it also covers SQL Server
check web https://assets.test/ || status=1
exit "$status"
