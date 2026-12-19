#!/usr/bin/env bash
set -euo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
(
  cd "$root/upstream/netbird"
  go test ./shared/management/networkmap ./shared/management/networkmap/nmdata ./shared/management/types ./client/internal/acl
  go test -tags devcert ./management/server -run '^TestValidateRoutedSourcePolicy$' -count=1
)
(
  cd "$root/upstream/dashboard"
  npm ci
  npm run test:unit
)
