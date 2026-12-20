#!/usr/bin/env bash
set -euo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
(
  cd "$root/upstream/netbird"
  go test ./shared/management/networkmap ./shared/management/networkmap/nmdata ./shared/management/types ./client/internal/acl
  go test -tags devcert ./management/server -run '^(TestValidateRoutedSourcePolicy|TestAddPeer_SequentialAllocation|TestAddPeer_SequentialDNSLabelCollision|TestAddPeer_HostnameCollisionRejected.*|TestAddPeer_IPCollisionKeepsLabel|TestDefaultAccountManager_UpdateAccountSettings_PeerIPAllocationMode)$' -count=1
  go test -tags devcert ./management/server/types ./management/server/http/handlers/accounts -run '^(TestAllocateSequentialPeerIP|TestAccounts_.*)$' -count=1
  go test -tags devcert ./management/server/store -run '^(Test_AccountSettings_SaveAndRetrieve|TestSqlite_PeerIPAllocationModeMigration)$' -count=1
)
(
  cd "$root/upstream/dashboard"
  npm ci
  npm run test:unit
)
