#!/usr/bin/env bash
set -euo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
mkdir -p "$root/upstream"
for project in netbird dashboard; do
  if [[ -e "$root/upstream/$project" ]]; then
    echo "Refusing to modify existing upstream/$project; use a fresh checkout." >&2
    exit 1
  fi
done
checkout() {
  local project="$1" revision="$2" dir="$root/upstream/$1"
  git init -q "$dir"
  git -C "$dir" remote add origin "https://github.com/netbirdio/$project.git"
  git -C "$dir" fetch --depth=1 origin "$revision"
  git -C "$dir" checkout --detach FETCH_HEAD
  [[ "$(git -C "$dir" rev-parse HEAD)" == "$revision" ]]
  git -C "$dir" apply --check "$root/patches/$project.patch"
  git -C "$dir" apply "$root/patches/$project.patch"
}
checkout netbird 4e4ed365f7691babb7a44d5d5be85a70784ea8a9
checkout dashboard a511ae95e09c5f1dfcde9e875ad98697aef5a606
