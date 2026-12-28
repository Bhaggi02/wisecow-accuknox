#!/usr/bin/env bash
set -Eeuo pipefail

if [[ $# -ne 1 ]]; then
  echo "Usage: $0 <http-or-https-url>" >&2
  exit 2
fi

url=$1
timeout=${TIMEOUT_SECONDS:-5}

if ! command -v curl >/dev/null 2>&1; then
  echo "curl is required but was not found." >&2
  exit 2
fi
if [[ ! $timeout =~ ^[1-9][0-9]*$ ]]; then
  echo "TIMEOUT_SECONDS must be a positive integer." >&2
  exit 2
fi

if ! status=$(curl --location --silent --show-error \
  --connect-timeout "$timeout" --max-time "$timeout" \
  --output /dev/null --write-out '%{http_code}' "$url" 2>/dev/null); then
  status=${status:-000}
fi

if [[ $status =~ ^2[0-9]{2}$ ]]; then
  printf 'UP: %s returned HTTP %s\n' "$url" "$status"
  exit 0
fi

printf 'DOWN: %s returned HTTP %s or did not respond\n' "$url" "${status:-000}" >&2
exit 1
