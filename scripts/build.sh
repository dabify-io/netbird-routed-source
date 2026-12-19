#!/usr/bin/env bash
set -euo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
dist="$root/dist"
version=0.85.2-routed-source.2
flags="-s -w -X github.com/netbirdio/netbird/version.version=$version"
if [[ -e "$dist" ]]; then
  echo "Refusing to overwrite $dist; use a fresh checkout." >&2
  exit 1
fi
mkdir -p "$dist"
(
  cd "$root/upstream/netbird"
  mkdir -p linux/amd64
  CGO_ENABLED=1 GOOS=linux GOARCH=amd64 go build -trimpath -buildvcs=false -ldflags "$flags" -o linux/amd64/netbird-server ./combined
  CGO_ENABLED=1 GOOS=linux GOARCH=amd64 go build -trimpath -buildvcs=false -ldflags "$flags" -o linux/amd64/netbird-mgmt ./management
  CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -trimpath -buildvcs=false -tags load_wgnt_from_rsrc -ldflags "$flags" -o "$dist/netbird-linux-arm64" ./client
  CGO_ENABLED=0 GOOS=linux GOARCH=arm GOARM=7 go build -trimpath -buildvcs=false -tags load_wgnt_from_rsrc -ldflags "$flags" -o "$dist/netbird-linux-armv7" ./client
  for image in combined management; do
    if [[ "$image" == combined ]]; then name=netbird-server; else name=netbird-management; fi
    docker build --platform linux/amd64 --build-arg TARGETPLATFORM=linux/amd64 -f "$image/Dockerfile" -t "netbird-routed-source/$name:$version" .
    docker save -o "$dist/$name-amd64.tar" "netbird-routed-source/$name:$version"
  done
)
(
  cd "$root/upstream/dashboard"
  # Match the pinned dashboard upstream build, including its RDP assets.
  printf '{}\n' > .local-config.json
  mkdir -p public/ironrdp-pkg
  gh release download v0.0.2 --repo netbirdio/IronRDP --pattern '*.ts' --pattern '*.js' --pattern ironrdp_web_bg.wasm --dir public/ironrdp-pkg
  NEXT_TELEMETRY_DISABLED=1 NEXT_PUBLIC_DASHBOARD_VERSION="$version" npm run build
  docker build --platform linux/amd64 -f docker/Dockerfile -t "netbird-routed-source/netbird-dashboard:$version" .
  docker save -o "$dist/netbird-dashboard-amd64.tar" "netbird-routed-source/netbird-dashboard:$version"
)
(cd "$dist" && sha256sum -- netbird-* > SHA256SUMS)
