#!/bin/sh
# Stop and uninstall the agent only on removal, not during an upgrade.
set -eu
case "${1:-}" in
    remove|deconfigure) ;;
    *) exit 0 ;;
esac
if [ ! -d /run/systemd/system ]; then
    echo "NetBird service cleanup deferred: systemd is not running." >&2
    exit 0
fi
load_state=$(systemctl show --property=LoadState --value netbird.service) || {
    if [ "$load_state" != "not-found" ]; then
        echo "Unable to inspect NetBird service before removal." >&2
        exit 1
    fi
}
case "$load_state" in
    not-found|masked) exit 0 ;;
    loaded)
        deb-systemd-invoke stop netbird.service
        if systemctl is-active --quiet netbird.service; then
            echo "NetBird is still running; refusing to remove the agent." >&2
            exit 1
        fi
        /usr/bin/netbird service uninstall
        systemctl daemon-reload
        ;;
    *) echo "Unexpected NetBird service LoadState: $load_state" >&2; exit 1 ;;
esac
