#!/bin/sh
# Use the upstream service installer for fresh installs; preserve the existing
# service unit, admin drop-ins, and registration on upgrades.
set -eu
case "${1:-}" in
    configure|abort-upgrade|abort-remove|abort-deconfigure) ;;
    *) exit 0 ;;
esac
if [ -f /etc/sysconfig/netbird ]; then chmod 0600 /etc/sysconfig/netbird; fi
if [ ! -d /run/systemd/system ]; then
    echo "NetBird packaged, but systemd is not running. On the target, run netbird service install and netbird service start if needed." >&2
    exit 0
fi
systemctl daemon-reload
load_state=$(systemctl show --property=LoadState --value netbird.service) || {
    if [ "$load_state" != "not-found" ]; then
        echo "Unable to inspect existing NetBird service." >&2
        exit 1
    fi
}
case "$load_state" in
    not-found)
        /usr/bin/netbird service install
        systemctl daemon-reload
        deb-systemd-invoke start netbird.service
        ;;
    loaded)
        if systemctl is-active --quiet netbird.service; then
            deb-systemd-invoke restart netbird.service
        else
            echo "Preserving the existing stopped NetBird service."
        fi
        ;;
    masked) echo "NetBird service is masked; preserving administrator choice." ;;
    *) echo "Unexpected NetBird service LoadState: $load_state" >&2; exit 1 ;;
esac
