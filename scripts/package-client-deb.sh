#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
usage() {
    echo "Usage: $0 NETBIRD_SOURCE_DIRECTORY ARM_CLIENT_BINARY arm64|armhf OUTPUT_DIRECTORY" >&2
    exit 2
}
[[ $# == 4 ]] || usage
script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source_dir="$(cd -- "$1" && pwd)"
binary="$(realpath -- "$2")"
arch="$3"
out="$(cd -- "$4" && pwd)"
deb_version="0.85.2+routed.source.2-1"
client_version="0.85.2-routed-source.2"
[[ -f "$binary" && -s "$binary" && -f "$source_dir/LICENSE" ]] || usage
case "$arch" in
    arm64) goarch=arm64; machine=AArch64; bits=ELF64 ;;
    armhf) goarch=arm; machine=ARM; bits=ELF32 ;;
    *) usage ;;
esac
header="$(readelf -h "$binary")"
grep -Eq "Class:[[:space:]]+$bits([[:space:]]|$)" <<< "$header"
grep -Eq "Machine:[[:space:]]+$machine([[:space:]]|$)" <<< "$header"
meta="$(go version -m "$binary")"
grep -Fxq $'\tpath\tgithub.com/netbirdio/netbird/client' <<< "$meta"
grep -Fxq $'\tbuild\tGOOS=linux' <<< "$meta"
grep -Fxq $'\tbuild\tGOARCH='"$goarch" <<< "$meta"
grep -Fxq $'\tbuild\tCGO_ENABLED=0' <<< "$meta"
if [[ "$arch" == armhf ]]; then
    grep -Eq $'^\tbuild\tGOARM=7(,hardfloat)?$' <<< "$meta"
fi
if ! grep -aFq "$client_version" "$binary"; then
    echo "Missing expected routed-source version label: $client_version" >&2
    exit 1
fi
dpkg --validate-version "$deb_version"
dpkg --compare-versions "$deb_version" gt 0.85.2
dest="$out/netbird_${deb_version}_${arch}.deb"
[[ ! -e "$dest" ]] || { echo "Refusing to overwrite $dest" >&2; exit 1; }
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
pkg="$work/package"
install -d -m 0755 "$pkg/DEBIAN" "$pkg/usr/bin" "$pkg/usr/share/doc/netbird"
install -m 0755 "$binary" "$pkg/usr/bin/netbird"
install -m 0755 "$script_dir/debian-postinst.sh" "$pkg/DEBIAN/postinst"
install -m 0755 "$script_dir/debian-prerm.sh" "$pkg/DEBIAN/prerm"
install -m 0644 "$source_dir/LICENSE" "$pkg/usr/share/doc/netbird/copyright"
(
    cd "$source_dir"
    CGO_ENABLED=0 GOARM=7 GOFLAGS="${GOFLAGS:-} -buildvcs=false" sh release_files/collect-licenses.sh \
        -t load_wgnt_from_rsrc "$pkg/usr/share/doc/netbird/licenses" ./client "$goarch"
)
chmod -R u=rwX,go=rX "$pkg/usr/share/doc/netbird/licenses"
cat > "$pkg/usr/share/doc/netbird/README.routed-source" <<DOC
Unofficial routed-source build of NetBird $client_version.
Upstream: https://github.com/netbirdio/netbird/tree/4e4ed365f7691babb7a44d5d5be85a70784ea8a9
The source patch and build recipe are in the netbird-routed-source repository.
This ARM build uses the tested static agent configuration, without optional PKCS#11.
No bundled setup keys, peer identities or state files.
Existing stopped and masked services are not started by the upgrade.
On a systemd-less chroot, first boot requires explicit service installation/start.
Use apt-mark hold netbird to prevent automatic replacement by the official package.
Upgrade deliberately to a compatible newer routed-source release; do not downgrade a newer client.
DOC
installed_size="$(du -sk "$pkg/usr" | awk '{print $1}')"
cat > "$pkg/DEBIAN/control" <<CTRL
Package: netbird
Version: $deb_version
Architecture: $arch
Maintainer: NetBird Routed Source contributors <maintainers@example.invalid>
Installed-Size: $installed_size
Section: net
Priority: optional
Depends: ca-certificates, systemd, init-system-helpers
Homepage: https://netbird.io/
Description: NetBird client with routed-source subnet access
 Unofficial downstream build for enrolled Linux devices. Preserves original routed
 subnet sources in the access control map and the local input firewall.
 This package replaces the existing NetBird CLI and service executable.
CTRL
(cd "$pkg" && find usr -type f -print0 | sort -z | xargs -0 md5sum > DEBIAN/md5sums)
command -v dpkg-deb >/dev/null
dpkg-deb --build --root-owner-group "$pkg" "$work/package.deb"
[[ "$(dpkg-deb -f "$work/package.deb" Package)" == netbird ]]
[[ "$(dpkg-deb -f "$work/package.deb" Version)" == "$deb_version" ]]
[[ "$(dpkg-deb -f "$work/package.deb" Architecture)" == "$arch" ]]
dpkg-deb -x "$work/package.deb" "$work/check"
dpkg-deb -e "$work/package.deb" "$work/control"
cmp "$binary" "$work/check/usr/bin/netbird"
[[ -x "$work/check/usr/bin/netbird" && -x "$work/control/postinst" && -x "$work/control/prerm" ]]
sh -n "$work/control/postinst"
sh -n "$work/control/prerm"
(cd "$work/check" && md5sum --quiet -c "$work/control/md5sums")
[[ ! -e "$dest" ]] || exit 1
install -m 0644 "$work/package.deb" "$dest"
echo "Verified $dest"
