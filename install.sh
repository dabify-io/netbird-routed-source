#!/usr/bin/env bash
# Adapted from NetBird release_files/install.sh (BSD-3-Clause), which credits
# https://github.com/physk/netbird-installer. See LICENSES/NetBird.txt.
# Routed-source downstream: the only supported assets are Debian ARM packages.
set -Eeuo pipefail
umask 022
fail() { printf 'netbird installer: %s\n' "$*" >&2; exit 1; }
usage() {
  cat <<'HELP'
Install or upgrade the unofficial NetBird routed-source Linux client.
Usage: bash install.sh [--hold] [--download-only] [--help]
NETBIRD_RELEASE selects a versioned tag (default: this script's release).
NETBIRD_REPOSITORY selects the trusted owner/netbird-routed-source repository.
Supports Debian/Raspberry Pi OS arm64 and armhf (ARMv7); never falls back to stock.
--hold pins the package against automatic upgrades; review security updates manually.
--download-only verifies the package and prints the matching digest without installing.
The installer never enrolls a peer or accepts setup keys.
HELP
}
hold=false; download_only=false
while (( $# )); do
  case "$1" in
    --hold) hold=true ;;
    --download-only) download_only=true ;;
    -h|--help) usage; exit 0 ;;
    *) fail "Unknown argument: $1" ;;
  esac
  shift
done
[[ $(uname -s) == Linux ]] || fail 'Linux is required.'
for c in curl dpkg dpkg-deb sha256sum awk mktemp; do
  command -v "$c" >/dev/null || fail "Missing required command: $c"
done
arch=$(dpkg --print-architecture)
case "$arch" in
  arm64) ;;
  armhf) case "$(uname -m)" in armv7l|armv8l|aarch64) ;; *) fail 'armhf requires an ARMv7 or newer CPU.';; esac ;;
  *) fail "Unsupported Debian package architecture: $arch (expected arm64 or armhf)." ;;
esac
repo=${NETBIRD_REPOSITORY:-@RELEASE_REPOSITORY@}
[[ $repo =~ ^[A-Za-z0-9][A-Za-z0-9-]{0,38}/netbird-routed-source$ ]] || fail 'Set NETBIRD_REPOSITORY to the trusted owner/netbird-routed-source repository.'
tag=${NETBIRD_RELEASE:-v0.85.2-routed-source.3}
[[ $tag =~ ^v([0-9]+\.[0-9]+\.[0-9]+)-routed-source\.([0-9]+)$ ]] || fail 'Invalid release tag; expected vX.Y.Z-routed-source.N.'
version=${BASH_REMATCH[1]}; revision=${BASH_REMATCH[2]}
deb_version="$version+routed.source.$revision-1"
file="netbird_$version-routed.source.${revision}-1_${arch}.deb"
base="https://github.com/$repo/releases/download/$tag"
work=$(mktemp -d "${TMPDIR:-/tmp}/netbird-routed-source.XXXXXXXX") || fail 'Cannot create temporary directory.'
trap 'rm -rf -- "$work"' EXIT
fetch() { curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 15 --max-time 600 --output "$2" "$1"; }
printf 'Fetching %s from %s\n' "$file" "$repo/$tag"
fetch "$base/SHA256SUMS" "$work/SHA256SUMS"
fetch "$base/$file" "$work/$file"
# Reject missing, duplicated, malformed, or path-bearing checksum records.
record=$(awk -v file="$file" '$2 == file && NF == 2 && $1 ~ /^[0-9a-f]+$/ && length($1) == 64 { n++; line=$1 "  " file } END { if(n != 1) exit 1; print line }' "$work/SHA256SUMS") || fail 'Missing or ambiguous SHA256 record.'
(cd "$work" && printf '%s\n' "$record" | sha256sum -c -) || fail 'Checksum verification failed.'
[[ $(dpkg-deb -f "$work/$file" Package) == netbird ]] || fail 'Unexpected package name.'
[[ $(dpkg-deb -f "$work/$file" Architecture) == "$arch" ]] || fail 'Incorrect package architecture.'
[[ $(dpkg-deb -f "$work/$file" Version) == "$deb_version" ]] || fail 'Incorrect Debian package version.'
if $download_only; then printf 'Verified %s\n%s\n' "$file" "$record"; exit 0; fi
command -v apt-get >/dev/null || fail 'apt-get is required.'
command -v dpkg-query >/dev/null || fail 'dpkg-query is required.'
installed=$(dpkg-query -W -f='${Status}\t${Version}\n' netbird 2>/dev/null || true)
if [[ $installed == 'install ok installed'$'\t'* ]]; then
  current=${installed#*$'\t'}
  dpkg --compare-versions "$deb_version" ge "$current" || fail "Refusing to downgrade installed NetBird $current."
fi
if command -v netbird >/dev/null && [[ $(command -v netbird) != /usr/bin/netbird ]]; then
  fail 'An existing NetBird is outside /usr/bin; check its service executable before upgrading.'
fi
if command -v systemctl >/dev/null && [[ -d /run/systemd/system ]]; then
  unit=$(systemctl show -p ExecStart --value netbird.service 2>/dev/null || true)
  [[ -z $unit || $unit == *'path=/usr/bin/netbird ;'* ]] || fail 'The service uses a nonstandard executable; review it before updating.'
fi
sudo_cmd=()
if (( EUID != 0 )); then command -v sudo >/dev/null || fail 'Run as root or install sudo.'; sudo_cmd=(sudo); fi
# Files are public, but retain owner-only write permissions while permitting APT's sandbox to read them.
chmod 0755 "$work"; chmod 0644 "$work/$file"
"${sudo_cmd[@]}" apt-get install --no-install-recommends "$work/$file"
if $hold; then "${sudo_cmd[@]}" apt-mark hold netbird; fi
/usr/bin/netbird version
printf 'Installation complete. Existing enrollment is preserved.\nFor a new peer, run netbird up with your own management URL and setup key.\n'
