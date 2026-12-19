# Deploy NetBird Routed Source on MikroTik CHR

This unofficial downstream release uses x86_64 MikroTik Cloud Hosted Router, RouterOS v7, and its matching Container package. The TAR files are container images, not RouterOS .npk packages. Use the combined server (management, signal, relay and STUN) and dashboard. The separate management image is solely for existing split deployments; never run both against one database.

## 1. Prepare

- Enable container access in device mode and install the matching Container package. See the [RouterOS container documentation](https://help.mikrotik.com/docs/spaces/ROS/pages/84901929/Container).
- Allow sufficient memory (at least 2 GB recommended for a new deployment), disk space and independent console access. Back up your router and data before proceeding.
- Set a DNS A record for `netbird.example.com` to your public WAN IP. Replace the example hostname everywhere. Add AAAA only for working IPv6. Open TCP 80/443 and UDP 3478 on the cloud firewall and RouterOS. Avoid conflicts with router management or existing port forwards.
- Download `netbird-server-amd64.tar`, `netbird-dashboard-amd64.tar` and `SHA256SUMS` from one release. Verify checksums on a trusted workstation and upload the images via WinBox Files or SFTP. Choose an official reviewed Traefik v3 version.

All IPs below are fictional examples; select an unused subnet and your actual interface names, storage paths, and public address. Do not blindly paste into a production router.

## 2. Configure container networking

```routeros
/interface/bridge/add name=netbird-containers
/ip/address/add address=10.250.250.1/28 interface=netbird-containers
/interface/veth/add name=netbird-server-veth address=10.250.250.2/28 gateway=10.250.250.1
/interface/veth/add name=netbird-dashboard-veth address=10.250.250.3/28 gateway=10.250.250.1
/interface/veth/add name=netbird-proxy-veth address=10.250.250.4/28 gateway=10.250.250.1
/interface/bridge/port/add bridge=netbird-containers interface=netbird-server-veth
/interface/bridge/port/add bridge=netbird-containers interface=netbird-dashboard-veth
/interface/bridge/port/add bridge=netbird-containers interface=netbird-proxy-veth
```

The bridge address is the gateway; veth addresses belong to containers. Verify that your Internet-facing interface is in WAN. If your existing Internet masquerade does not cover container traffic, add a scoped rule:

```routeros
/ip/firewall/nat/add chain=srcnat src-address=10.250.250.0/28 out-interface-list=WAN action=masquerade comment="Container Internet access"
```

Allow required outbound DNS/HTTPS, forwarding and return traffic before existing drop rules. This NAT is for Internet access only, not routed LAN-to-overlay traffic.

## 3. Prepare server and TLS configuration

Generate the combined-server configuration using the [pinned upstream quickstart](https://github.com/netbirdio/netbird/blob/4e4ed365f7691babb7a44d5d5be85a70784ea8a9/infrastructure_files/getting-started.sh) on an isolated Linux staging host, using its embedded identity provider and Traefik option. See [configuration reference](https://docs.netbird.io/selfhosted/maintenance/configuration-files). Keep the generated relay secret, encryption keys and other required fields; use fresh cryptographic random values per deployment. Never commit generated configuration, secrets, certificates, or database to GitHub. Do not run a second production server on the staging machine.

Upload config.yaml to /netbird/server-config. Set the following fields in the generated config (excerpt only, not a complete config):

```yaml
server:
  listenAddress: ":80"
  exposedAddress: "https://netbird.example.com:443"
  stunPorts: [3478]
  dataDir: /var/lib/netbird
  auth:
    issuer: "https://netbird.example.com/oauth2"
    dashboardRedirectURIs:
      - "https://netbird.example.com/nb-auth"
      - "https://netbird.example.com/nb-silent-auth"
    cliRedirectURIs: ["http://localhost:53000/"]
  reverseProxy:
    trustedHTTPProxies: ["10.250.250.4/32"]
  store:
    engine: sqlite
```

Create two nonempty files in /netbird/proxy-config. `traefik.yml`:

```yaml
entryPoints:
  web:
    address: ":80"
    http:
      redirections:
        entryPoint:
          to: websecure
          scheme: https
  websecure:
    address: ":443"
providers:
  file:
    filename: /etc/traefik/dynamic.yml
    watch: true
certificatesResolvers:
  letsencrypt:
    acme:
      email: REPLACE_WITH_YOUR_EMAIL
      storage: /letsencrypt/acme.json
      httpChallenge:
        entryPoint: web
log:
  level: INFO
```

`dynamic.yml` (replace host and veth addresses):

```yaml
http:
  routers:
    grpc:
      rule: 'Host(`netbird.example.com`) && (PathPrefix(`/signalexchange.SignalExchange/`) || PathPrefix(`/management.ManagementService/`) || PathPrefix(`/management.ProxyService/`))'
      priority: 100
      entryPoints: [websecure]
      service: grpc
      tls: {certResolver: letsencrypt}
    backend:
      rule: 'Host(`netbird.example.com`) && (PathPrefix(`/api`) || PathPrefix(`/oauth2`) || PathPrefix(`/relay`) || PathPrefix(`/ws-proxy/`))'
      priority: 90
      entryPoints: [websecure]
      service: backend
      tls: {certResolver: letsencrypt}
    dashboard:
      rule: 'Host(`netbird.example.com`)'
      priority: 1
      entryPoints: [websecure]
      service: dashboard
      tls: {certResolver: letsencrypt}
  services:
    grpc:
      loadBalancer:
        servers: [{url: "h2c://10.250.250.2:80"}]
    backend:
      loadBalancer:
        servers: [{url: "http://10.250.250.2:80"}]
    dashboard:
      loadBalancer:
        servers: [{url: "http://10.250.250.3:80"}]
```

Traefik terminates HTTPS; gRPC requires h2c to the upstream server. UDP STUN is separate. HTTP-01 certificate issuance requires public TCP 80. Preserve certificate storage privately and persistently. See the [external reverse-proxy reference](https://docs.netbird.io/selfhosted/external-reverse-proxy).

## 4. Create mounts and containers

Create the required directories on persistent storage and upload config before importing images. Verify RouterOS syntax for your version and use a suitable disk path.

```routeros
/container/mounts/add list=netbird-server src=/netbird/server-config dst=/etc/netbird mode=ro
/container/mounts/add list=netbird-server src=/netbird/server-data dst=/var/lib/netbird mode=rw
/container/mounts/add list=netbird-proxy src=/netbird/proxy-config dst=/etc/traefik mode=ro
/container/mounts/add list=netbird-proxy src=/netbird/certificates dst=/letsencrypt mode=rw
/container/envs/add list=netbird-dashboard key=NETBIRD_MGMT_API_ENDPOINT value=https://netbird.example.com
/container/envs/add list=netbird-dashboard key=NETBIRD_MGMT_GRPC_API_ENDPOINT value=https://netbird.example.com
/container/envs/add list=netbird-dashboard key=AUTH_AUDIENCE value=netbird-dashboard
/container/envs/add list=netbird-dashboard key=AUTH_CLIENT_ID value=netbird-dashboard
/container/envs/add list=netbird-dashboard key=AUTH_AUTHORITY value=https://netbird.example.com/oauth2
/container/envs/add list=netbird-dashboard key=USE_AUTH0 value=false
/container/envs/add list=netbird-dashboard key=AUTH_SUPPORTED_SCOPES value="openid profile email groups"
/container/envs/add list=netbird-dashboard key=AUTH_REDIRECT_URI value=/nb-auth
/container/envs/add list=netbird-dashboard key=AUTH_SILENT_REDIRECT_URI value=/nb-silent-auth
/container/envs/add list=netbird-dashboard key=NGINX_SSL_PORT value=443
/container/envs/add list=netbird-dashboard key=LETSENCRYPT_DOMAIN value=none
/container/add file=netbird-server-amd64.tar name=netbird-server interface=netbird-server-veth root-dir=/netbird/images/server mountlists=netbird-server logging=yes start-on-boot=no
/container/add file=netbird-dashboard-amd64.tar name=netbird-dashboard interface=netbird-dashboard-veth root-dir=/netbird/images/dashboard envlists=netbird-dashboard logging=yes start-on-boot=no
/container/config/set registry-url=https://registry-1.docker.io
/container/add remote-image=traefik:REVIEWED_VERSION name=netbird-proxy interface=netbird-proxy-veth root-dir=/netbird/images/proxy mountlists=netbird-proxy logging=yes start-on-boot=no
```

Replace REVIEWED_VERSION with an actual pinned Traefik tag. Wait for extraction, then:

```routeros
/container/start [find where name="netbird-server"]
/container/start [find where name="netbird-dashboard"]
/container/start [find where name="netbird-proxy"]
/container/print detail
/log/print where topics~"container"
```

## 5. Forward public ports

Replace documentation-only address 203.0.113.10 with your actual WAN IP. Put destination NAT rules before conflicting forwards:

```routeros
/ip/firewall/nat/add chain=dstnat in-interface-list=WAN dst-address=203.0.113.10 protocol=tcp dst-port=80,443 action=dst-nat to-addresses=10.250.250.4 comment="NetBird HTTPS and ACME"
/ip/firewall/nat/add chain=dstnat in-interface-list=WAN dst-address=203.0.113.10 protocol=udp dst-port=3478 action=dst-nat to-addresses=10.250.250.2 to-ports=3478 comment="NetBird STUN"
```

Add narrowly scoped forward-chain permits for these destination-NAT connections ahead of existing drops, if necessary. Match connection-nat-state=dstnat in filter rules, not NAT rules. Do not expose metrics, health checks, backend HTTP, or router administration. Verify DNS, TLS, and HTTPS from another network. If ACME times out, check the cloud firewall, dstnat/forward counters and proxy logs. For an agent on the same CHR, configure source and destination hairpin NAT for TCP 80/443 and UDP 3478 or suitable split DNS that also preserves correct STUN routing. See [NetBird hairpin guidance](https://docs.netbird.io/selfhosted/maintenance/scaling/hairpin-nat-and-split-dns). Never disable TLS certificate verification.

Complete first-owner setup with your own credentials. Verify management, signal, relay and STUN using a pilot client before enabling start-on-boot.

## 6. Configure routing and access control

The server is not the overlay gateway: use a separate NetBird client container as a routing peer, with its own veth and persistent state. The upstream client is sufficient if it is not a routed-source destination. Enroll with your own management URL and limited setup key. Route the actual NetBird overlay CIDR through the client container veth, not the server. Ensure the source LAN's router reaches the overlay through CHR. Preserve original source IP addresses rather than masquerading.

1. Create separate groups for the gateway and downstream devices; no device-to-device access policy.
2. In Network Routes advertise the intended source IPv4 subnet via the single explicitly designated gateway. Disable masquerade; distribute to the destination group. Avoid overlapping physical LANs or competing routes.
3. Establish a narrowly scoped ordinary gateway-to-device access policy. In Access Control → Add Policy choose **Routed subnet source**, the exact route, destination group, one-way direction, and only necessary protocols/ports. Remove broad All-to-All where isolation is required. Destination Linux clients must use the matching patched release.
4. From an authorized source, test the destination overlay IP. On a pilot Linux peer run `sudo netbird status --detail`, `sudo wg show wt0 allowed-ips`, `sudo nft list chain ip netbird netbird-acl-input-rules` and `sudo tcpdump -ni wt0 icmp`. Verify the original source is preserved, unauthorized peers and subnets cannot initiate traffic, and policy removal revokes access. Test physical Ethernet independently.

## 7. Upgrade and rollback

Check server version and topology first. Never downgrade a newer database. Back up DB, config, state and certificates; keep original images and record existing veths/mounts/envlists privately. Stop old server/dashboard, import matching TARs into new root directories, retain their original veths/mounts, and start exactly one management instance and dashboard. Keep the existing TLS proxy configuration. Verify state, peer connectivity and isolation before enabling automatic startup. Before reverting to stock, remove routed-source policies on the patched server and let peers reconcile; restore compatible backups if necessary. Pilot Debian client upgrades using an independent console. Never overwrite production settings with example configuration.
