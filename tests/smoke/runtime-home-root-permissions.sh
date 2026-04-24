#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../.." && pwd)"
script="$repo_root/scripts/platform/create-runtime-user.sh"

echo "test: create-runtime-user keeps runtime home root traversable"

if ! grep -Fq 'install -d -m 0711 "$home_root"' "$script"; then
  echo "error: create-runtime-user.sh does not keep the runtime home root traversable" >&2
  exit 1
fi

echo "ok: runtime home root permission check passed"
