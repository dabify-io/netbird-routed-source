#!/usr/bin/env bash
# Exercise installer selection and integrity checks without network or root.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/bin" "$work/assets"
version=0.85.2+routed.source.2-1
for arch in arm64 armhf; do
  mkdir -p "$work/pkg-$arch/DEBIAN"
  cat > "$work/pkg-$arch/DEBIAN/control" <<CTRL
Package: netbird
Version: $version
Architecture: $arch
Maintainer: Test <test@example.invalid>
Description: Installer test fixture, not installable NetBird
CTRL
  dpkg-deb --build --root-owner-group "$work/pkg-$arch" "$work/assets/netbird_0.85.2-routed.source.2-1_$arch.deb" >/dev/null
done
(cd "$work/assets" && sha256sum -- *.deb > SHA256SUMS)
cat > "$work/bin/dpkg" <<'MOCK'
#!/bin/bash
if [[ $1 == --print-architecture ]]; then printf '%s\n' "$FAKE_ARCH"; else exec /usr/bin/dpkg "$@"; fi
MOCK
cat > "$work/bin/uname" <<'MOCK'
#!/bin/bash
case "$1" in -s) echo Linux;; -m) echo armv7l;; *) exit 1;; esac
MOCK
cat > "$work/bin/curl" <<'MOCK'
#!/bin/bash
set -eu
while [[ $# -gt 0 ]]; do
  case "$1" in --output) out=$2; shift 2;; https://*) url=$1; shift;; *) shift;; esac
done
[[ "$url" == https://github.com/test-owner/netbird-routed-source/releases/download/v0.85.2-routed-source.2/* ]]
cp -- "$ASSETS/${url##*/}" "$out"
MOCK
cat > "$work/bin/apt-get" <<'MOCK'
#!/bin/sh
exit 99
MOCK
chmod +x "$work/bin/"*
export PATH="$work/bin:$PATH" ASSETS="$work/assets" NETBIRD_REPOSITORY=test-owner/netbird-routed-source
for FAKE_ARCH in arm64 armhf; do
  export FAKE_ARCH
  bash "$root/install.sh" --download-only >/dev/null
done
export FAKE_ARCH=amd64
if bash "$root/install.sh" --download-only >/dev/null 2>&1; then echo 'Accepted unsupported arch' >&2; exit 1; fi
export FAKE_ARCH=arm64
printf 'tampered' >> "$ASSETS/netbird_0.85.2-routed.source.2-1_arm64.deb"
if bash "$root/install.sh" --download-only >/dev/null 2>&1; then echo 'Accepted tampered deb' >&2; exit 1; fi
printf 'Installer selection, metadata, and checksum tests passed.\n'
