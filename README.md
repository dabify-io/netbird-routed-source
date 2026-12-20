# NetBird Routed Source

An unofficial downstream patch kit for NetBird 0.85.2. It adds **Routed subnet source** access policies for selected routed IPv4 subnets to reach enrolled Linux peers while preserving original source IPs, ordinary peer isolation and explicit access control. It is not affiliated with or endorsed by NetBird GmbH.

## Install

Download the versioned install.sh and SHA256SUMS from this repository's Releases page. Inspect the installer, verify its checksum and run it with Bash on Debian/Raspberry Pi OS ARM64 or ARMv7/armhf. See [Debian installation](scripts/DEBIAN-PACKAGES.md). The installer verifies HTTPS downloads and package metadata, preserves existing enrollment and refuses unsupported architectures or downgrades. No management URL or setup key is embedded.

For MikroTik CHR x86_64, download the server and dashboard image TARs and follow [Deploying on MikroTik](MIKROTIK.md). The standalone management TAR is an alternative for existing split deployments — not an extra combined-server container.

## Why this exists

A routing peer can forward LAN packets without masquerading, but the destination's stock peer firewall permits only the gateway's overlay IP. WireGuard AllowedIPs and a distributed route do not themselves grant firewall authorization. This extension adds a narrowly scoped, one-way source subnet rule instead of weakening ACLs or hiding source addresses through NAT.

Use the matching patched server, dashboard and destination Linux agent. The routing peer may remain stock if it is not also a destination. Advertise the exact source IPv4 subnet through a single explicitly authorized routing peer, disable route masquerade, distribute the route to the destination group, and create a narrow ordinary gateway-to-device policy. Add a one-way **Routed subnet source** policy for that route with only the required protocol and ports. Remove broad All-to-All access if peer isolation is required.

## Sequential peer IPv4 allocation

Starting with release `v0.85.2-routed-source.3`, new and existing accounts default to sequential IPv4 allocation. New peers receive the lowest free address in their account's configured IPv4 range. Deleted peers' addresses can be reused; network, broadcast and internal DNS resolver addresses are reserved. The existing database uniqueness constraint is preserved and registrations select addresses within the insertion transaction.

To choose a different strategy, open **Settings → Networks → Peer IPv4 Allocation**, select **Sequential** or **Random**, and click **Save Changes**. Switching modes does not renumber existing peers or alter IPv6 allocation. Changing the **Network Range** itself still uses the upstream reallocation behavior; do not change it if you want to preserve assigned addresses.

The setting is saved in the management database and exposed as `peer_ip_allocation_mode` (`"sequential"` or `"random"`) through the account settings REST API. Older API clients that omit it do not reset it. Upgrade the management/server and dashboard together; no client update is required solely for this allocation feature. Back up the database before upgrading and pilot with console access.

## Build and release

Run **Actions → Build NetBird Routed Source → Run workflow** on the default branch. The workflow fetches [NetBird](https://github.com/netbirdio/netbird) at 4e4ed365f7691babb7a44d5d5be85a70784ea8a9 and [Dashboard](https://github.com/netbirdio/dashboard) at a511ae95e09c5f1dfcde9e875ad98697aef5a606, applies the patches, runs regression tests, builds images and binaries, packages ARM clients and publishes the versioned prerelease with installer, checksums and corresponding source archives. No personal credentials are needed; GitHub supplies its ephemeral workflow token. Existing release tags are not overwritten.

## Security and scope

The server validates exact enabled non-masqueraded IPv4 route ownership, destination membership, one-way policy, protocol/ports, capability and ordinary gateway admission before creating client INPUT rules. A non-enrolled source has no NetBird peer identity; the authorized gateway is trusted to carry the advertised prefix. Initial limitations: no HA routing-peer groups, DNS routes, IPv6 source routing, overlapping gateways, mixed resources, posture checks, NetBird SSH/VNC identity protocols or general forwarding ACLs. Advertising a subnet overlapping an endpoint's physical LAN can cause asymmetric routing; this change does not solve OS route selection.

Pilot with independent console access. Verify permitted and denied sources, peer isolation, restricted ports, policy removal, agent restart and route/gateway changes. Back up config/database before upgrades. Remove routed-source policies while still on the patched server and let clients reconcile before reverting to stock; never downgrade a newer database.

## License and attribution

Upstream NetBird components retain their BSD-3-Clause and AGPL-3.0 licenses, and Dashboard retains AGPL-3.0. Changes are provided under the respective upstream component licenses. The source archives in every release include the applied patched sources and LICENSE files; the build-kit archive contains the build instructions and patches. The Debian installer adaptation retains upstream installer attribution and the NetBird BSD license.
