#!/usr/bin/env bash
set -euo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
[[ ! -e source-dist/source-netbird.tar.gz && ! -e source-dist/source-dashboard.tar.gz && ! -e source-dist/source-build-kit.tar.gz ]]
mkdir -p source-dist
# Run after bootstrap and before compilation or dependency installation.
# Stage the patched source (including added files) in disposable upstream indexes.
for project in netbird dashboard; do
  git -C "upstream/$project" add -A
  tree=$(git -C "upstream/$project" write-tree)
  git -C "upstream/$project" archive --format=tar --prefix="$project/" "$tree" | gzip -n > "source-dist/source-$project.tar.gz"
done
# The build kit contains the exact committed recipe, not .git history.
git archive --format=tar --prefix=netbird-routed-source/ HEAD | gzip -n > source-dist/source-build-kit.tar.gz
