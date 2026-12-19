#!/usr/bin/env bash
# Test lifecycle actions with isolated mocks, never a real service manager.
set -euo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/systemd" "$tmp/sysconfig"
export PATH="$tmp/bin:$PATH" NB_TEST_LOG="$tmp/log" NB_TEST_ACTIVE="$tmp/active"
export NB_TEST_LOAD="loaded" NB_TEST_STOP_BLOCKED=0
cat > "$tmp/bin/systemctl" <<'MOCK'
#!/bin/sh
printf 'systemctl %s\n' "$*" >> "$NB_TEST_LOG"
case "$1" in
  show) printf '%s\n' "$NB_TEST_LOAD"; [ "$NB_TEST_LOAD" != not-found ] ;;
  is-active) test -e "$NB_TEST_ACTIVE" ;;
  daemon-reload) exit 0 ;;
  *) exit 2 ;;
esac
MOCK
cat > "$tmp/bin/deb-systemd-invoke" <<'MOCK'
#!/bin/sh
printf 'deb-systemd-invoke %s\n' "$*" >> "$NB_TEST_LOG"
if [ "$1" = stop ] && [ "$NB_TEST_STOP_BLOCKED" = 0 ]; then
    rm -f "$NB_TEST_ACTIVE"
fi
MOCK
cat > "$tmp/bin/netbird" <<'MOCK'
#!/bin/sh
printf 'netbird %s\n' "$*" >> "$NB_TEST_LOG"
MOCK
chmod +x "$tmp/bin/"*
for hook in postinst prerm; do
    sed -e "s|/run/systemd/system|$tmp/systemd|g" \
        -e "s|/etc/sysconfig/netbird|$tmp/sysconfig/netbird|g" \
        -e "s|/usr/bin/netbird|$tmp/bin/netbird|g" \
        "$root/debian-$hook.sh" > "$tmp/$hook"
    sh -n "$tmp/$hook"
done
assert_call() { grep -Fxq -- "$1" "$NB_TEST_LOG"; }
assert_no_call() { if grep -Fq -- "$1" "$NB_TEST_LOG"; then cat "$NB_TEST_LOG"; exit 1; fi; }
reset_log() { : > "$NB_TEST_LOG"; rm -f "$NB_TEST_ACTIVE"; }
reset_log; export NB_TEST_LOAD=not-found
sh "$tmp/postinst" configure
assert_call "netbird service install"
assert_call "deb-systemd-invoke start netbird.service"
assert_no_call "service uninstall"
reset_log; export NB_TEST_LOAD=loaded
touch "$NB_TEST_ACTIVE"
printf 'test-only\n' > "$tmp/sysconfig/netbird"
chmod 0644 "$tmp/sysconfig/netbird"
sh "$tmp/postinst" configure 0.85.2
assert_call "deb-systemd-invoke restart netbird.service"
assert_no_call "netbird service"
[[ "$(stat -c %a "$tmp/sysconfig/netbird")" == 600 ]]
reset_log
sh "$tmp/postinst" configure 0.85.2
assert_no_call "deb-systemd-invoke"
assert_no_call "netbird service"
reset_log; export NB_TEST_LOAD=masked
sh "$tmp/postinst" configure 0.85.2
assert_no_call "deb-systemd-invoke"
assert_no_call "netbird service"
reset_log; export NB_TEST_LOAD=loaded
touch "$NB_TEST_ACTIVE"
sh "$tmp/prerm" upgrade 0.85.2+routed.source.2-1
[[ ! -s "$NB_TEST_LOG" && -e "$NB_TEST_ACTIVE" ]]
reset_log; touch "$NB_TEST_ACTIVE"
sh "$tmp/prerm" remove
assert_call "deb-systemd-invoke stop netbird.service"
assert_call "netbird service uninstall"
reset_log; touch "$NB_TEST_ACTIVE"; export NB_TEST_STOP_BLOCKED=1
if sh "$tmp/prerm" remove; then echo "Unexpected removal success" >&2; exit 1; fi
assert_no_call "netbird service uninstall"
reset_log; export NB_TEST_LOAD=error
if sh "$tmp/postinst" configure; then echo "Unexpected configuration success" >&2; exit 1; fi
assert_no_call "netbird service"
reset_log; rmdir "$tmp/systemd"
sh "$tmp/postinst" configure
sh "$tmp/prerm" remove
[[ ! -s "$NB_TEST_LOG" ]]
echo "9 Debian lifecycle scenarios passed (isolated service mocks)."
