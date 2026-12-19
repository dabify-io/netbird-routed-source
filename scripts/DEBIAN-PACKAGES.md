# Debian installation and upgrade

Use Debian or Raspberry Pi OS on ARM64 or ARMv7/armhf. Verify architecture with `dpkg --print-architecture`. This release does not include desktop UI, RPM, Windows, macOS or ARMv6 packages. The internal package version uses `+routed.source.N-1`, while the filename uses `-routed.source.N-1`. The client reports `X.Y.Z-routed-source.N`.

Download `install.sh` and `SHA256SUMS` from the exact versioned GitHub Release. Inspect the script, verify its checksum and run it:

    grep -F '  install.sh' SHA256SUMS | sha256sum -c -
    bash install.sh

The installer verifies the matching package checksum, package identity, architecture and version before invoking APT. No setup key or management URL is embedded. It does not replace APT repository trust configuration or silently downgrade. Use `bash install.sh --hold` only if you want to prevent automatic replacement by a stock package; deliberately unhold and install a compatible update when appropriate. The checksum authenticates integrity relative to a trusted release, not independently signed provenance.

### Existing peer

Use independent console access and a maintenance window. Verify the existing service executable is /usr/bin/netbird, using `systemctl cat netbird`. Keep a restorable backup of configuration and state (normally /etc/netbird and /var/lib/netbird if present), and the previous trusted package. Do not re-enroll or downgrade. Fresh installs use the upstream service installer; active existing services restart without rewriting registration, stopped/masked services are preserved, and systemd-less chroots need manual service setup. Verify `netbird version` and `sudo netbird status --detail`. The static ARM build omits optional PKCS#11 support. Pilot the real install before fleet rollout.

### New peer

Create a limited, short-lived setup key from your own server, store it in a protected root-readable temporary file, and enroll:

    sudo netbird up --management-url https://netbird.example.com --setup-key-file /root/netbird-setup-key

Replace the example domain, delete the temporary key file after use, and verify management, signal and relay. Never include secrets in a release, repository, package or script.
